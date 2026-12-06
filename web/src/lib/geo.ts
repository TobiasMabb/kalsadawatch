export type LngLat = { lng: number; lat: number };
export type Accuracy = 'good' | 'fair' | 'poor' | 'unknown';

/** Great-circle distance in metres (haversine). */
export function distanceM(a: LngLat, b: LngLat): number {
	const R = 6371008.8;
	const rad = (d: number) => (d * Math.PI) / 180;
	const dLat = rad(b.lat - a.lat);
	const dLng = rad(b.lng - a.lng);
	const h =
		Math.sin(dLat / 2) ** 2 + Math.cos(rad(a.lat)) * Math.cos(rad(b.lat)) * Math.sin(dLng / 2) ** 2;
	return 2 * R * Math.asin(Math.sqrt(h));
}

/** Spec thresholds: poor accuracy is over 50 m. */
export function accuracyLabel(meters: number | null | undefined): Accuracy {
	if (meters == null || Number.isNaN(meters)) return 'unknown';
	if (meters <= 15) return 'good';
	if (meters <= 50) return 'fair';
	return 'poor';
}

export type LocationDecision =
	| { source: 'none'; needsPin: true; ask: false }
	| { source: 'exif' | 'device'; needsPin: boolean; ask: false }
	| { source: 'both-disagree'; needsPin: false; ask: true; gapM: number };

/**
 * Spec section 14: no location -> place the pin by hand; EXIF and device differing by more than
 * 100 m -> ask which is right; poor accuracy (over 50 m) -> require the user to confirm the pin.
 */
export function decideLocation(
	exif: LngLat | null,
	device: (LngLat & { accuracyM: number | null }) | null
): LocationDecision {
	if (!exif && !device) return { source: 'none', needsPin: true, ask: false };
	if (exif && device) {
		const gapM = distanceM(exif, device);
		if (gapM > 100) return { source: 'both-disagree', needsPin: false, ask: true, gapM };
		return { source: 'exif', needsPin: accuracyLabel(device.accuracyM) === 'poor', ask: false };
	}
	if (exif) return { source: 'exif', needsPin: false, ask: false };
	return { source: 'device', needsPin: accuracyLabel(device!.accuracyM) === 'poor', ask: false };
}
