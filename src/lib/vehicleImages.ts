export type VehicleImage = { model: string; image: string; source: string };
// 官方车型图（透明底 WebP）。顺序与 vehicleModels 保持一致，方便按车型选择。
export const vehicleImages: VehicleImage[] = [
  { model: '星越L', image: '/images/vehicles/xingyue-l.webp', source: 'https://xingyue.geely.com/xingyuel' },
  { model: '星瑞', image: '/images/vehicles/xingrui.webp', source: 'https://preface.geely.com/preface' },
  { model: '博越', image: '/images/vehicles/boyue.webp', source: 'https://boyue.geely.com/2027kuanboyue' },
  { model: '星舰7', image: '/images/vehicles/galaxy-xingjian7.webp', source: 'https://www.galaxy-geely.com/p145' },
  { model: '星耀7', image: '/images/vehicles/galaxy-xingyao7.webp', source: 'https://www.galaxy-geely.com/xingyao7' },
  { model: '星耀8', image: '/images/vehicles/galaxy-xingyao8.webp', source: 'https://www.galaxy-geely.com/P171' },
  { model: '银河A7', image: '/images/vehicles/galaxy-a7.webp', source: 'https://www.galaxy-geely.com/A7' },
  { model: '银河E5', image: '/images/vehicles/galaxy-e5.webp', source: 'https://www.galaxy-geely.com/quanxinE5' },
  { model: '银河L6', image: '/images/vehicles/galaxy-l6.webp', source: 'https://www.galaxy-geely.com/l6' },
  { model: '银河L7', image: '/images/vehicles/galaxy-l7.webp', source: 'https://www.galaxy-geely.com/l7EMi' },
  { model: '领克07', image: '/images/vehicles/lynk-07.webp', source: 'https://www.lynkco.com.cn/cars/07' },
  { model: '领克08', image: '/images/vehicles/lynk-08.webp', source: 'https://www.lnkco.com.cn/cars/08' },
  { model: 'M7', image: '/images/vehicles/galaxy-m7.webp', source: 'https://www.galaxy-geely.com/M7' },
  { model: 'TT', image: '/images/vehicles/galaxy-tt.webp', source: 'https://www.galaxy-geely.com/YHTT' },
  { model: '星愿', image: '/images/vehicles/xingyuan.webp', source: 'https://xy.geely.com/jlxy' },
];
export function vehicleImageFor(model: string | null | undefined): string | null {
  return vehicleImages.find(item => item.model === model)?.image || null;
}
