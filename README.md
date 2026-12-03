# ESP Studio

一个基于浏览器的 ESP32 / ESP8266 烧录、串口监视与工具箱。整个程序通过 [Web Serial API](https://developer.mozilla.org/docs/Web/API/Web_Serial_API) 和 [esptool-js](https://github.com/espressif/esptool-js) 在网页内运行：无需安装任何软件，固件也始终不会离开你的电脑。

![Programmer](docs/screenshots/programmer.jpg)

## 功能特性

### 烧录
- 通过与引导程序（bootloader）通信，自动识别芯片型号、MAC 地址、晶振频率和 USB 桥接芯片。
- 可同时烧录多个镜像文件（bootloader、分区表、`boot_app0`、应用程序），每个文件可指定独立地址。地址会根据常见文件名自动推测，并检查是否存在重叠。
- 可配置 flash 模式、频率和容量，支持自动检测 flash 容量，并在烧录前校验文件是否装得下。
- 写入后可选择进行 MD5 校验。
- 支持从 URL 加载固件，或通过链接预载：`?fw=<url>&addr=<hex>`（多文件可重复该参数对）。
- 整片擦除（full chip erase）。
- 烧录完成后自动重新连接并打开串口监视器。

### 串口控制台
- 时间戳、自动滚动、命令历史记录，以及可选择的换行符。
- 带高亮的文本过滤器、级别过滤器（全部 / 警告 / 错误），并自动高亮错误和 panic 信息。
- 可编辑的快捷命令，在多次访问之间保持记忆。
- 手动控制 DTR/RTS、复位以及强制进入 bootloader 模式。
- 实时串口绘图仪：发送 `25.4`、`1, 2, 3` 或 `temp:25.4,hum:40`，数值即可被绘制成图表。支持暂停、调整时间窗口并导出为 CSV。
- 将日志导出为文本。

![Serial console](docs/screenshots/console.jpg)

### 工具
- **备份 / 恢复：** 将整个 flash 读取为 `.bin` 文件，之后可再写回。

  ![Backup and restore](docs/screenshots/backup.jpg)

- **分区表：** 从开发板读取分区表，以 ESP-IDF CSV 形式编辑（校验对齐、重叠和 flash 边界），并写回。可将预编译的 NVS、SPIFFS、LittleFS 或 FAT 镜像写入分区，或下载某个分区。

  ![Partition editor](docs/screenshots/partitions.jpg)

- **堆栈回溯：** 载入固件的 `.elf` 文件并粘贴崩溃报告，将回溯地址翻译成函数名。目前仅解析函数名，行号需要 `addr2line`。

### 应用
- 深色 / 浅色主题，支持葡萄牙语（PT-PT）、英语和中文。
- 可作为 PWA 安装，加载一次后即可离线使用。
- 各项设置（波特率、换行符、烧录选项、快捷命令等）保存在浏览器中。

## 支持的硬件

ESP32、ESP32-S2、ESP32-S3、ESP32-C2、ESP32-C3、ESP32-C6、ESP32-H2、ESP32-P4 和 ESP8266，可通过浏览器能识别的任意 USB 串口桥接芯片连接（CP210x、CH340、FTDI，或 S2/S3/C3/C6 的原生 USB）。

## 浏览器支持

Web Serial 在基于 Chromium 的桌面浏览器（Chrome、Edge、Opera、Brave）中可用，Firefox 和 Safari 尚不支持。页面必须通过 HTTPS 或 `localhost` 访问。

## 运行方法

### 环境要求

- [Node.js](https://nodejs.org/)（建议使用当前 LTS 版本，并自带 npm）。
- 一个支持 Web Serial 的桌面浏览器（Chrome / Edge / Opera / Brave）。

### 开发模式

```bash
# 1. 安装依赖（首次运行）
npm install

# 2. 启动开发服务器（带热更新）
npm run dev
```

启动后终端会显示本地地址（默认 `http://localhost:5173/`），用浏览器打开即可。修改源码后页面会自动刷新。

也可以使用项目自带的启动脚本，它会在缺少依赖时自动安装，并在退出时清理后台进程：

```bash
./run.sh           # 等价于 npm run dev
./run.sh preview   # 生产构建 + 本地预览（见下文）
```

### 生产构建与本地预览

```bash
npm run build      # 生成生产构建到 dist/
npm run preview    # 本地预览生产构建
```

### 部署说明

`vite.config.js` 中生产构建的默认基础路径为 `/esp32/`（对应部署地址 `https://home.joaquim.org/esp32/`）。如需部署在域名根路径，请在构建时覆盖：

```bash
BASE_PATH=/ npm run build
```

由于 Web Serial 要求 HTTPS，将 `dist/` 部署到任意静态托管服务（如 GitHub Pages、Vercel、Netlify）或你自己的 HTTPS 服务器即可。

### 使用流程

1. 打开页面，点击 **连接设备**（Connect Device），选择串口。
2. 在 **烧录**（Programmer）页面选择要烧录的 `.bin` 文件及其地址。
3. 在 **串口**（Console）页面查看输出、发送命令。
4. 在 **工具**（Tools）页面进行备份、分区表编辑或堆栈回溯。

## 项目结构

```
src/
  App.vue                  主界面：连接、烧录、控制台
  components/              SerialPlotter 和各个工具页面
  lib/                     MD5、flash 镜像助手、分区表、ELF 读取器、
                           日志分类、绘图仪解析、存储
public/                    web 清单、图标和 service worker
tools_blink/               PlatformIO 工程，用于简单的 LED 测试固件
docs/screenshots/          本 README 使用的截图
```

## 注意事项与限制

- esptool-js 在修改 flash 参数时会错误地重写 bootloader 头部，因此 ESP Studio 会自行修补头部（并重新计算附加的 SHA-256 摘要）。将选项保持为 **Keep** 则会原样写入文件。
- flash 备份按 256 KB 分块读取，因为 esptool-js 在大块单次读取时会变得非常慢。读取大容量 flash 时建议使用更高的波特率（921600）。
- 从 URL 加载固件需要服务器允许 CORS，例如 `raw.githubusercontent.com` 或 `cdn.jsdelivr.net`。GitHub 的 release 附件通常不允许。
- 使用原生 USB 的开发板在复位后可能重新枚举；如果端口无法自动重新打开，请手动重新连接。
- 烧录、读取和信号相关功能基于 esptool-js API 编写，尚未在所有芯片系列上完整验证。

## 许可证

[MIT](LICENSE) © 2026 joaquim.org
