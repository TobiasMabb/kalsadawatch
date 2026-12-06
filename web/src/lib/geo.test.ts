import { describe, it, expect } from 'vitest';
import { distanceM, accuracyLabel, decideLocation } from './geo';
import { targetSize, isHeic } from './image';

const a = { lng: 118.75, lat: 9.75 };

describe('geo', () => {
	it('distance is ~111 m per 0.001 degree of latitude', () => {
		const d = distanceM(a, { lng: 118.75, lat: 9.751 });
		expect(d).toBeGreaterThan(110);
		expect(d).toBeLessThan(112);
	});
	it('accuracy labels follow the spec thresholds', () => {
		expect(accuracyLabel(10)).toBe('good');
		expect(accuracyLabel(40)).toBe('fair');
		expect(accuracyLabel(51)).toBe('poor');
		expect(accuracyLabel(null)).toBe('unknown');
	});
	it('no location at all -> manual pin', () => {
		expect(decideLocation(null, null)).toMatchObject({ source: 'none', needsPin: true });
	});
	it('exif and device within 100 m -> use exif, no question', () => {
		const r = decideLocation(a, { lng: 118.7505, lat: 9.75, accuracyM: 12 });
		expect(r).toMatchObject({ source: 'exif', ask: false, needsPin: false });
	});
	it('exif and device over 100 m apart -> ask which is right', () => {
		const r = decideLocation(a, { lng: 118.76, lat: 9.75, accuracyM: 12 });
		expect(r.ask).toBe(true);
	});
	it('poor device accuracy -> require pin confirmation', () => {
		const r = decideLocation(null, { ...a, accuracyM: 80 });
		expect(r).toMatchObject({ source: 'device', needsPin: true });
	});
});

describe('image', () => {
	it('scales the long side to 1600 and never upscales', () => {
		expect(targetSize(4000, 3000)).toEqual({ width: 1600, height: 1200 });
		expect(targetSize(3000, 4000)).toEqual({ width: 1200, height: 1600 });
		expect(targetSize(800, 600)).toEqual({ width: 800, height: 600 });
	});
	it('detects HEIC by type or extension', () => {
		expect(isHeic(new File([], 'a.HEIC'))).toBe(true);
		expect(isHeic(new File([], 'a.jpg', { type: 'image/heic' }))).toBe(true);
		expect(isHeic(new File([], 'a.jpg', { type: 'image/jpeg' }))).toBe(false);
	});
});
