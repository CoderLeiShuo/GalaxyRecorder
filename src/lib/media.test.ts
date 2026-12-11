import { describe, expect, it } from 'vitest';
import { clampSeek, parseWifiQr, playerTime } from './media';
describe('custom media controls', () => {
  it('bounds seeking and formats long recordings', () => {
    expect(clampSeek(-2, 120)).toBe(0); expect(clampSeek(300, 120)).toBe(120); expect(clampSeek(NaN, 120)).toBe(0);
    expect(playerTime(3661.8)).toBe('1:01:01'); expect(playerTime(59.9)).toBe('00:59');
  });
  it('reads escaped hotspot names without losing QR delimiters', () => {
    expect(parseWifiQr('WIFI:T:WPA;S:Car\\;WiFi;P:abcd\\:efgh\\;ijkl;;')).toEqual({ ssid: 'Car;WiFi', password: 'abcd:efgh;ijkl', type: 'WPA', hidden: false });
    expect(() => parseWifiQr('https://example.com')).toThrow(); expect(() => parseWifiQr('WIFI:S:car;T:WEP;P:x;;')).toThrow();
  });
  it('keeps WPA3 and hidden hotspot flags of the car QR code', () => {
    expect(parseWifiQr('WIFI:S:CarHotspot;T:WPA3;P:carpass123;H:true;;')).toEqual({ ssid: 'CarHotspot', password: 'carpass123', type: 'WPA3', hidden: true });
    expect(parseWifiQr('WIFI:S:CarHotspot;T:SAE;P:carpass123;;').type).toBe('SAE');
    expect(parseWifiQr('WIFI:S:CarHotspot;;')).toEqual({ ssid: 'CarHotspot', password: '', type: 'NOPASS', hidden: false });
    expect(parseWifiQr('WIFI:S:CarHotspot;P:carpass123;;').type).toBe('WPA');
    expect(() => parseWifiQr('WIFI:S:car;T:WPA;P:short;;')).toThrow();
  });
});
