# 记录仪图片 · 车型图库

在「更换记录仪图片」弹窗里增加「按车型选择」图库。用户可以直接点自己的车型，把首页记录仪展示位换成该车型的官方透明底车图；也可以继续上传自己的 PNG / WebP。

## 行为

- 图库覆盖软件支持的全部 15 个车型，顺序与 `src/lib/vehicle.ts` 的 `vehicleModels` 一致。
- 点选车型后立即保存并关闭弹窗；当前使用的车型图会高亮。
- 「恢复默认图片」回到 `public/images/glacier-device.webp`（记录仪产品图）。
- 自定义上传仍然走 `prepareDeviceImage`：PNG/WebP、≤12 MB、≤4000 万像素、最长边缩到 1200px，以 PNG data URL 保存。
- 预置车型图只存静态路径（如 `/images/vehicles/galaxy-a7.webp`），不转 data URL，避免把数 MB 图片写进设置和 `localStorage`。

## 图片

来源为吉利银河、吉利汽车、领克官网的透明底车型 PNG，裁掉透明边距后统一缩到最长边 900px，转为保留 alpha 的 WebP（质量 86）。15 张合计约 452 KB。

| 车型 | 文件 | 尺寸 | 来源页面 |
| --- | --- | --- | --- |
| 星越L | `xingyue-l.webp` | 720×289 | https://xingyue.geely.com/xingyuel |
| 星瑞 | `xingrui.webp` | 648×208 | https://preface.geely.com/preface |
| 博越 | `boyue.webp` | 720×281 | https://boyue.geely.com/2027kuanboyue |
| 星舰7 | `galaxy-xingjian7.webp` | 672×269 | https://www.galaxy-geely.com/p145 |
| 星耀7 | `galaxy-xingyao7.webp` | 728×231 | https://www.galaxy-geely.com/xingyao7 |
| 星耀8 | `galaxy-xingyao8.webp` | 750×234 | https://www.galaxy-geely.com/P171 |
| 银河A7 | `galaxy-a7.webp` | 900×282 | https://www.galaxy-geely.com/A7 |
| 银河E5 | `galaxy-e5.webp` | 650×245 | https://www.galaxy-geely.com/quanxinE5 |
| 银河L6 | `galaxy-l6.webp` | 900×307 | https://www.galaxy-geely.com/l6 |
| 银河L7 | `galaxy-l7.webp` | 623×248 | https://www.galaxy-geely.com/l7EMi |
| 领克07 | `lynk-07.webp` | 900×292 | https://www.lynkco.com.cn/cars/07 |
| 领克08 | `lynk-08.webp` | 652×245 | https://www.lnkco.com.cn/cars/08 |
| M7 | `galaxy-m7.webp` | 695×261 | https://www.galaxy-geely.com/M7 |
| TT | `galaxy-tt.webp` | 750×231 | https://www.galaxy-geely.com/YHTT |
| 星愿 | `xingyuan.webp` | 638×264 | https://xy.geely.com/jlxy |

原图多位于 `dm30webimages.geely.com/GeelyPromotion/` 与 `dm30webimages.lynkco.com.cn/LynkCoPortal/`，文件名和尺寸记录在 `public/images/vehicles/_report.json`。

## 代码

- `src/lib/vehicleImages.ts`：15 个车型到图片路径、官网来源的映射；`vehicleImageFor(model)` 供后续自动匹配使用。
- `src/AppearanceEditor.tsx`：`kind === 'image'` 时渲染图库网格；点选调用原有的 `save_appearance`。
- `src/device-ui.css`：`.appearance-presets` / `.appearance-preset` 网格样式。
- `src-tauri/src/settings.rs`：`validate_device_image` 增加 `PRESET_DEVICE_IMAGES` 白名单，只接受这 15 个静态路径；其他路径仍然拒绝，自定义图片仍只收 PNG data URL。

## 验证

- `npm test`：10 个文件 / 40 项通过（新增 3 项车型图库映射与文件存在性检查）。
- `tools/check_vehicle_ui.cjs`：22 项通过，其中新增「15 张车型图可选并应用到首页」检查。
- 弹窗截图：`analysis/vehicle-gallery-dialog.png`。
- 其余 UI 脚本：连接状态 17、媒体 37、原生播放器 14、日期分组 16、工作流 13 项通过。`check_ui.cjs` 与 `check_connection_ui.cjs` 在 HEAD 上就依赖已移除的演示模式/旧连接流程，属于既有失效，本次未改动它们。

> 车型图片版权归吉利汽车、领克汽车所有，仅用于用户识别自己的车型；本项目与上述公司无隶属关系。
