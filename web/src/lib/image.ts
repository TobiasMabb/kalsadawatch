export const MAX_LONG_SIDE = 1600;
export const MAX_BYTES = 500 * 1024;

/** Scale so the long side is at most `max`, keeping aspect ratio. Never upscales. */
export function targetSize(width: number, height: number, max = MAX_LONG_SIDE) {
	const long = Math.max(width, height);
	if (long <= max) return { width, height };
	const s = max / long;
	return { width: Math.round(width * s), height: Math.round(height * s) };
}

export function isHeic(file: File): boolean {
	return /heic|heif/i.test(file.type) || /\.(heic|heif)$/i.test(file.name);
}

export type Compressed = { blob: Blob; width: number; height: number; quality: number; steps: number };

/**
 * Resize and re-encode to JPEG under MAX_BYTES. Browser only.
 * Honours EXIF orientation, lowers quality first, then dimensions.
 */
export async function compressImage(file: Blob): Promise<Compressed> {
	const bitmap = await createImageBitmap(file, { imageOrientation: 'from-image' });
	let { width, height } = targetSize(bitmap.width, bitmap.height);
	let quality = 0.85;
	let steps = 0;
	for (;;) {
		steps++;
		const canvas = document.createElement('canvas');
		canvas.width = width;
		canvas.height = height;
		canvas.getContext('2d')!.drawImage(bitmap, 0, 0, width, height);
		const blob: Blob = await new Promise((res, rej) =>
			canvas.toBlob((b) => (b ? res(b) : rej(new Error('encode failed'))), 'image/jpeg', quality)
		);
		if (blob.size <= MAX_BYTES || steps >= 12) {
			bitmap.close();
			return { blob, width, height, quality, steps };
		}
		if (quality > 0.55) quality = Math.round((quality - 0.1) * 100) / 100;
		else {
			width = Math.round(width * 0.85);
			height = Math.round(height * 0.85);
		}
	}
}
