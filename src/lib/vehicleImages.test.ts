import {describe,it,expect} from 'vitest';
import {existsSync} from 'node:fs';
import {vehicleModels} from './vehicle';
import {vehicleImages,vehicleImageFor} from './vehicleImages';
describe('built-in vehicle picture gallery',()=>{
 it('covers every supported model once in app order',()=>{expect(vehicleImages.map(item=>item.model)).toEqual(vehicleModels);expect(new Set(vehicleImages.map(item=>item.image)).size).toBe(vehicleModels.length);});
 it('ships bundled webp files from official pages',()=>{for(const item of vehicleImages){expect(item.image).toMatch(/^\/images\/vehicles\/[a-z0-9-]+\.webp$/);expect(existsSync(new URL('../../public'+item.image,import.meta.url))).toBe(true);expect(item.source).toMatch(/^https:\/\//);}});
 it('resolves a model to its picture without guessing',()=>{expect(vehicleImageFor('银河A7')).toBe('/images/vehicles/galaxy-a7.webp');expect(vehicleImageFor('不存在的车')).toBeNull();expect(vehicleImageFor(null)).toBeNull();});
});
