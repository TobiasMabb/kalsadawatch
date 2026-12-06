<script lang="ts">
	import { compressImage, isHeic, MAX_BYTES } from '../../lib/image';
	import { accuracyLabel, decideLocation, distanceM, type LngLat } from '../../lib/geo';

	type Device = (LngLat & { accuracyM: number | null }) | null;

	let busy = $state(false);
	let error = $state('');
	let previewUrl = $state('');
	let info = $state<Record<string, string>>({});
	let exif = $state<LngLat | null>(null);
	let device = $state<Device>(null);
	let log = $state('');

	const secure = typeof window !== 'undefined' ? window.isSecureContext : false;

	function kb(n: number) {
		return `${(n / 1024).toFixed(0)} KB`;
	}

	async function getDeviceLocation(): Promise<Device> {
		if (!('geolocation' in navigator)) return null;
		return new Promise((resolve) =>
			navigator.geolocation.getCurrentPosition(
				(p) => resolve({ lng: p.coords.longitude, lat: p.coords.latitude, accuracyM: p.coords.accuracy }),
				() => resolve(null),
				{ enableHighAccuracy: true, timeout: 10000, maximumAge: 0 }
			)
		);
	}

	async function onPick(e: Event) {
		const file = (e.currentTarget as HTMLInputElement).files?.[0];
		if (!file) return;
		busy = true;
		error = '';
		previewUrl = '';
		exif = null;
		info = {};
		const t0 = performance.now();
		try {
			info.file = `${file.name} · ${file.type || 'no type'} · ${kb(file.size)}`;

			// 1. EXIF GPS from the original file, before any re-encoding strips it.
			try {
				const { gps } = await import('exifr');
				const g = await gps(file);
				if (g && typeof g.latitude === 'number') exif = { lng: g.longitude, lat: g.latitude };
			} catch {
				/* no EXIF is a normal case */
			}

			// 2. Device location (needs https and permission).
			device = await getDeviceLocation();

			// 3. HEIC to JPEG only when the browser did not already convert it.
			let source: Blob = file;
			if (isHeic(file)) {
				const { default: heic2any } = await import('heic2any');
				const out = await heic2any({ blob: file, toType: 'image/jpeg', quality: 0.9 });
				source = Array.isArray(out) ? out[0] : out;
				info.heic = 'converted in browser';
			} else {
				info.heic = 'not needed';
			}

			// 4. Resize and compress.
			const c = await compressImage(source);
			info.output = `${c.width}×${c.height} · ${kb(c.blob.size)} · quality ${c.quality} · ${c.steps} pass(es)`;
			info.under_limit = c.blob.size <= MAX_BYTES ? 'yes' : 'NO';
			previewUrl = URL.createObjectURL(c.blob);
			info.time = `${Math.round(performance.now() - t0)} ms`;
		} catch (err) {
			error = err instanceof Error ? err.message : String(err);
		} finally {
			busy = false;
			summarize();
		}
	}

	function summarize() {
		const dec = decideLocation(exif, device);
		const gap = exif && device ? Math.round(distanceM(exif, device)) : null;
		log = [
			'KalsadaWatch phone test',
			`userAgent: ${navigator.userAgent}`,
			`secure context: ${secure}`,
			`file: ${info.file ?? '-'}`,
			`HEIC: ${info.heic ?? '-'}`,
			`output: ${info.output ?? '-'}`,
			`under 500 KB: ${info.under_limit ?? '-'}`,
			`time: ${info.time ?? '-'}`,
			`EXIF GPS: ${exif ? `${exif.lat.toFixed(5)}, ${exif.lng.toFixed(5)}` : 'none'}`,
			`device GPS: ${device ? `${device.lat.toFixed(5)}, ${device.lng.toFixed(5)} (±${Math.round(device.accuracyM ?? 0)} m, ${accuracyLabel(device.accuracyM)})` : 'none'}`,
			`EXIF vs device gap: ${gap == null ? '-' : gap + ' m'}`,
			`decision: ${dec.source}${dec.ask ? ' (ask user)' : ''}${dec.needsPin ? ' (pin confirm needed)' : ''}`,
			error ? `error: ${error}` : ''
		]
			.filter(Boolean)
			.join('\n');
	}

	async function copy() {
		try {
			await navigator.clipboard.writeText(log);
		} catch {
			/* user can select the text manually */
		}
	}
</script>

<svelte:head><title>Phone test · KalsadaWatch</title></svelte:head>

<main>
	<span class="badge">Day 1 spike</span>
	<h1>Phone test</h1>
	<p>Checks the camera, location, and photo size on your actual phone. Nothing is uploaded.</p>
	{#if !secure}
		<p class="bad">This page is not on https, so location will not work. Open the https preview link.</p>
	{/if}

	<h2>1. Take a photo of any road</h2>
	<p class="muted">Stand safely away from traffic. Run it twice: once with “Take Photo”, once with “Photo Library”.</p>
	<label class="btn" style="width:100%">
		{busy ? 'Working…' : 'Open camera or library'}
		<input type="file" accept="image/*" onchange={onPick} disabled={busy} hidden />
	</label>

	{#if error}<p class="bad">Error: {error}</p>{/if}

	{#if previewUrl}
		<img class="preview" src={previewUrl} alt="Your compressed upload" />
	{/if}

	{#if log}
		<h2>2. Send me this result</h2>
		<div class="card"><pre style="white-space:pre-wrap;margin:0;font-size:.85rem">{log}</pre></div>
		<button class="btn secondary" onclick={copy}>Copy result</button>
	{/if}
</main>
