<p align="center">
  <img src="./assets/readme/hero.png" width="100%" alt="RapooKeys — 雷柏 MT760 mini 跨设备软切换与按键自定义工具（macOS / Windows，通过 32 字节 0xBA HID 指令双击中键瞬切信道）">
</p>

<p align="center">
  <a href="#快速开始">快速开始</a> ·
  <a href="#工作原理">工作原理</a> ·
  <a href="#双击判定与菜单栏">交互与权限</a> ·
  <a href="#配置指南">配置指南</a> ·
  <a href="#windows-端">Windows 端</a> ·
  <a href="#常见问题排障">排障</a> ·
  <a href="#从源码构建">源码构建</a>
</p>

给**雷柏 MT760 mini**（及同协议雷柏多模鼠标）制作的 macOS / Windows 轻量切换工具。  
解决一个很具体的痛点：**不想翻过鼠标去拨底部的信道切换开关**——直接向接收器下发一条 32 字节 HID 厂商指令，双击中键（或 `Ctrl+↑`）或在菜单栏点一下即可瞬切设备。

> [!NOTE]
> 非官方开源工具。无线切换协议通过抓包逆向得到，与雷柏官方无关，使用风险自负。

---

## 能力总览

| 功能 | macOS | Windows |
| --- | :---: | :---: |
| 双击切换设备（中键双击 / 固件 `Ctrl+↑` 双击） | ✅ | — |
| 菜单栏 / 系统托盘常驻，列出所有设备一点即切 | ✅ | ✅ |
| 任意信道试切（1–4），用于确认新设备的真实信道号 | ✅ | ✅ |
| 修改 JSON 配置即时生效 | ✅ 免重启 | 重启托盘 |
| 鼠标侧键自定义重映射（任意键 / 组合键 / 鼠标键） | ✅ 可选 | — |
| 开机自启 | ✅ LaunchAgent | 手动放入启动目录 |
| 首次运行隐私权限引导 & 中键硬件诊断 | ✅ | — |

---

## 工作原理

<p align="center">
  <img src="./assets/readme/channel-switch.gif" width="100%" alt="0xBA 信道直切原理动画：主机 A 触发双击后，向 2.4G 接收器发送 32 字节报文 BA A5 AE 00 00 00 00 02，鼠标随即切换至主机 B">
</p>

接收器的 HID 复合接口（`usage=6`）支持一条 32 字节 Output Report，**第 8 字节（index 7）即目标信道号**（`1`–`4`，2.4G 接收器与蓝牙各占一个信道），无需局域网通信：

```text
ba a5 ae 00 00 00 00 [信道] 00 00 ...   (共 32 字节)
```

使用前只需记住两条协议前提：

1. **每台电脑都要装一份**：指令只能由「当前正持有鼠标」的那台主机发出，切走后需在对端切回（否则只能拨底部开关）。
2. **协议只能指定切到几号信道**：无法查询当前所在信道或枚举已配对设备，因此设备名称清单通过 `devices.json` 维护。

完整抓包记录与指令表见 [`rapoo_protocol.md`](rapoo_protocol.md)（另附可编辑静态原理图 [`channel-switch.svg`](assets/readme/channel-switch.svg)）。

---

## 快速开始

### 1. 下载并安装（macOS）

前往 [Releases](https://github.com/lastshrek/RapooMT760Mini-Driver-Mac/releases/latest) 下载对应安装包：

| 文件 | 适用场景 |
| --- | --- |
| `MT760-A.pkg` | **主机 A（推荐）**：本机在信道 1，双击切到信道 2 |
| `MT760-B.pkg` | **副机 B（推荐）**：本机在信道 2，双击切回信道 1 |
| `rapookeys-deploy.zip` | 免安装解压版（含 macOS App、Windows 托盘与部署脚本） |

**安装提示**：由于安装包不含 Developer ID Installer 签名，首次双击会被系统拦截——请右键安装包点「打开」，或前往「系统设置 → 隐私与安全性」点击**仍要打开**。安装完成后会自动启动菜单栏图标并配置开机自启。

<details>
<summary>不想走安装包？使用免安装解压版（rapookeys-deploy.zip）</summary>

解压 `rapookeys-deploy.zip`（或本地执行 `./package.sh` 生成）后在目录中运行：

```bash
cd rapookeys-deploy
./step1-allow-app.sh   # 解除隔离属性并打印本机接收器身份
./step2-menubar.sh     # 启动菜单栏常驻组件
```

也可以直接双击解压目录中的 `启动MT760.command`。更多多机配对流程见 [`双机协同指南.md`](双机协同指南.md) 与 [`安装包说明.md`](安装包说明.md)。

</details>

### 2. 首次运行必须授予两项权限

前往 **系统设置 → 隐私与安全性**，为 `RapooKeys` 开启以下两项并**重启程序**：

| 权限 | 用途 | 未开启的现象 |
| --- | --- | --- |
| **辅助功能** | 全局事件监听与按键合成 | 双击判定、侧键重映射全部失效 |
| **输入监控** | 读写接收器 HID 通道 | 发不出切换指令（日志提示 `0xBA 通道不可用`） |

> [!TIP]
> 菜单栏图标颜色即运行状态：**🟢 运行中** / **⚪️ 已停止** / **🟠 待授权**。使用 ad-hoc 签名重编译会改变二进制哈希，需要重新勾选权限；使用固定开发者证书签名则跨更新保留授权。

---

## 双击判定与菜单栏

<p align="center">
  <img src="./assets/readme/trigger-flow.svg" width="100%" alt="左栏展示 Ctrl+↑ 0.22 秒双击判定窗口：220ms 内二次按下则吞掉事件并发 0xBA 切设备，超时则原样补发调度中心；右栏展示 macOS 菜单栏三色状态灯、设备切换快捷键与两项必开权限">
</p>

### 为什么需要 `Ctrl+↑` 双击判定？

不少雷柏鼠标的「中键」在固件层并非标准鼠标中键（`button=2`），而是被直接映射成 macOS 调度中心快捷键 **`Ctrl+↑`**。此类鼠标在系统层根本不会产生 `button=2` 事件，导致常规中键双击永远无法触发。

`ctrlUpDoubleSwitch` 用 **0.22 秒时间窗**兼顾原生体验与双击切换：
- **单击照旧**：首次按下暂扣 0.22 秒，窗口内无第二次按下则原样补发 `Ctrl+↑`，正常呼出调度中心。
- **双击切设备**：0.22 秒内再次按下，两次快捷键均被吞掉并立即下发 `0xBA` 信道切换指令。

### 菜单栏交互

- **左键单击图标**：快速开启 / 暂停双击监听（不影响手动切换）。
- **右键（或长按）图标**：展开完整菜单——「切换设备 ▸（自动分配 `⌥⌘1…9`）」「任意信道 1–4 试切」「重新读取配置」「授权设置…」「中键硬件诊断（20 秒）」。

---

## 配置指南

### 最简双机配置

安装包默认写入 `~/.config/rapookeys/mappings.json` 与同目录的 `devices.json`。修改后打开一次菜单栏或点「重新读取配置」即可立即生效：

```jsonc
// 主机 A（本机信道 1，双击切到信道 2）
{ "selfChannel": 1, "doubleSwitchButtons": { "2": 2 }, "ctrlUpDoubleSwitch": 2 }

// 副机 B（本机信道 2，双击切回信道 1）
{ "selfChannel": 2, "doubleSwitchButtons": { "2": 1 }, "ctrlUpDoubleSwitch": 1 }
```

设备清单 `devices.json`（macOS 与 Windows 共用同一格式）：

```json
{
  "devices": [
    { "name": "A", "channel": 1, "note": "2.4G 接收器" },
    { "name": "B", "channel": 2, "note": "2.4G 接收器" },
    { "name": "Windows", "channel": 3, "note": "蓝牙" }
  ]
}
```

### 新增一台设备（4 步）

1. 菜单栏 → **切换设备 → 任意信道**，依次试切 `1`–`4`，观察指针跟到哪台机器即确认其信道号（同一台机器切换 macOS/Windows 双系统不占新信道，仅不同 2.4G 接收器与蓝牙各占一个）。
2. 在 `devices.json` 中追加该设备条目。
3. 打开一次菜单栏自动重载（或点「重新读取配置」）。
4. 如需双击直切到它，更新 `switchTarget` 或 `doubleSwitchButtons` / `ctrlUpDoubleSwitch` 里的目标信道号。

<details>
<summary>展开完整配置参考（查找顺序 / 全部字段 / 按键编号 / 侧键重映射）</summary>

#### 配置文件查找顺序

程序按以下优先级读取第一个存在的 `mappings.json`：
1. 命令行显式传入路径（如 `rapookeys sniff /path/to/mappings.json`）
2. 当前工作目录
3. App 所在目录（部署包根目录）
4. App 包内 `Resources/`
5. **`~/.config/rapookeys/mappings.json`**（安装包默认位置，日常改这里）

`devices.json` 查找顺序：`mappings.json` 同目录 → `~/.config/rapookeys/` → App 目录。

#### `mappings.json` 完整字段（全部可省，省略即关闭）

```json
{
  "buttons": {},
  "selfChannel": 1,
  "switchTarget": "B",
  "doubleSwitchButtons": { "2": 2 },
  "ctrlUpDoubleSwitch": 2,
  "switchButtons": {},
  "devices": []
}
```

| 字段 | 类型 | 说明 |
| --- | --- | --- |
| `buttons` | 对象 | 按键重映射。**默认空 = 不拦截任何鼠标键**，侧键与 DPI 键保持原生直通 |
| `selfChannel` | 数字 | 本机所在信道，仅用于在菜单里标记「本机」并置灰 |
| `switchTarget` | 字符串/数字 | 双击目标，可写设备名（如 `"B"`）或信道号；仅在下方两项未指定时生效 |
| `doubleSwitchButtons` | 对象 | 鼠标按键号 → 目标信道，**双击**触发（`{"2": 2}` = 双击中键切到 2） |
| `ctrlUpDoubleSwitch` | 数字 | **双击 `Ctrl+↑`** 触发的目标信道，适配固件占用了中键的鼠标 |
| `switchButtons` | 对象 | 鼠标按键号 → 目标信道，**单击立即**触发（无双击等待延迟，一般不用） |
| `devices` | 数组 | 内嵌设备清单；留空则读取独立的 `devices.json` |

#### 鼠标按键编号（CGEvent，从 0 开始）

| 编号 | 物理按键 |
| :---: | --- |
| `0` / `1` | 左键 / 右键 |
| `2` | 中键（滚轮按下） |
| `3` / `4` | 后退侧键 / 前进侧键 |

不确定具体编号时，点菜单栏「中键硬件诊断（20 秒）」并按下对应按键，日志会打印按键号与原始 HID 报文。

#### 可选：侧键重映射示例

```json
{
  "buttons": {
    "3": { "keyCode": 33, "flags": 1048576, "note": "后退侧键 → Cmd+[" },
    "4": { "keyCode": 30, "flags": 1048576, "note": "前进侧键 → Cmd+]" }
  }
}
```

- `keyCode`：虚拟键码（常用：`33` = `[`、`30` = `]`、`0` = `A`、`48` = `Tab`、`53` = `Esc`、`126` = `↑`）
- `flags`：修饰键位掩码，可相加（`1048576` Cmd、`131072` Shift、`262144` Ctrl、`524288` Option、`8388608` Fn）
- `button`：可映射为另一鼠标键（如 `{"button": 2}` 变成中键）；仅在按下时触发一次，抬起被吞掉，不会连发两次。

</details>

---

## Windows 端

Windows 端通过系统托盘发送同一条 `0xBA` 指令，无需安装额外驱动：

```bat
cd windows-tray
install.bat   :: 通过 pip 安装 hid / pystray / Pillow（失败自动回退默认源）
start.bat     :: 启动系统托盘
```

- **托盘菜单**：切换各设备 / 任意信道 1–4 试切 / 自检 / 退出
- **本机信道配置**：编辑 `windows-tray/self.json`（默认 `{"selfChannel": 3}`），设备清单与 macOS 共用同一份 `devices.json`
- **开机自启**：将 `start.bat` 的快捷方式放入 `shell:startup` 目录

---

## 常见问题排障

| 现象 | 原因与处理 |
| --- | --- |
| 双击完全没反应 | 先查是否多开进程：`pgrep -fl rapookeys`。多实例会互相抢事件与 `0xBA` 通道，`pkill -x rapookeys` 后重开 |
| 双击无反应，且日志无 `button=2` | 中键被固件映射为 `Ctrl+↑`。运行「中键硬件诊断」确认，并改用 `ctrlUpDoubleSwitch` |
| 单击中键不再弹出调度中心 | 配置了 `ctrlUpDoubleSwitch` 会暂扣首击 0.22s 再补发；同时确认日志首行含 `private-source=on` |
| 日志提示 `0xBA 通道不可用` | 「输入监控」未勾选，或勾选后尚未重启程序 |
| 重装或重编译后失效 | ad-hoc 签名变化导致 macOS TCC 授权失效，在隐私设置中移除并重新勾选一次即可 |
| 安装后未开机自启 | 检查 `~/Library/LaunchAgents/com.rapookeys.menubar.plist` 是否存在 |

### 已知限制

- **双端均需安装**：指令仅能从持有鼠标的一端下发，无法跨机抢夺连接。
- **无法自动枚举设备**：协议无「查询当前信道 / 读取配对列表」指令，设备清单需手工维护。
- **全局事件监听**：按键重映射按按键编号匹配，不区分外接鼠标型号；在密码框等系统「安全输入」焦点下，合成事件会被 macOS 主动丢弃。
- **固件层私有键不可截获**：目前仅确认 `0xBA` 信道指令可用；DPI 键、蓝牙配对键由固件内部消化，软件层不可见。

---

## 从源码构建

需要 Xcode Command Line Tools（`swiftc`），默认产出 `arm64 + x86_64` 通用二进制（最低支持 macOS 10.15）：

```bash
./build.sh          # 编译通用二进制 + 组装 RapooKeys.app + 签名
./build_pkg.sh      # 打包生成 MT760-A.pkg 与 MT760-B.pkg
./package.sh        # 打包生成 rapookeys-deploy.zip
```

打包前请先按需编辑 `devices.json`（`build_pkg.sh` 会通过 `gen_config.py` 读取该清单生成 A/B 两机配置）。  
签名会自动探测本机证书（优先 Developer ID，其次 Apple Development；无证书则退化为 ad-hoc），也可手动指定：

```bash
CODE_SIGN_IDENTITY="Developer ID Application: Your Name (TEAMID)" ./build.sh
```

<details>
<summary>展开开发者工具：CLI 诊断命令、macOS 15 打包说明与仓库目录</summary>

#### 命令行诊断工具

每次运行会在 `/tmp/rapookeys-<pid>.log` 写入日志（首行带 `build=` 版本标记）。

```bash
BIN=/Applications/RapooKeys.app/Contents/MacOS/rapookeys

$BIN bar                   # 菜单栏模式（默认入口）
$BIN setup                 # 强制打开授权引导窗口
$BIN sniff                 # 监听并打印鼠标/滚轮事件，用于确认按键编号
$BIN hid-probe             # 枚举接收器的 HID 接口
$BIN hid-probe --open      # 打开接口并实时打印原始报文
$BIN hid-cmd chan 1        # 直接切到信道 1
$BIN hid-cmd devices       # 列出所有 HID 设备
$BIN hid-cmd info          # 打印接收器身份与当前配置
```

> 从终端直接执行子命令通常无法继承 App 的 TCC 授权，容易出现 `0xBA 通道不可用`；日常排障优先查看 `/tmp/rapookeys-<pid>.log`。

#### macOS 15 打包避坑

macOS 15 会自动给本地文件附加 `com.apple.provenance` 扩展属性，`pkgbuild` 会将其打包成顶层 `._*` AppleDouble 垃圾文件，导致安装时报「软件包与 macOS 不兼容」。`build_pkg.sh` 末尾已自动调用 `clean_pkg.sh` 重建 Payload / Bom / Scripts 以清除这些文件。

#### 配置生成辅助

```bash
python3 gen_config.py 1 2              # 生成 A 机配置（本机 1，双击 → 2）
python3 gen_config.py --devices-only   # 仅生成 devices.json
```

#### 仓库目录结构

```text
main.swift             主程序（菜单栏、事件监听、0xBA HID 协议与硬件诊断）
devices.json           设备清单（打包时的唯一来源）
mappings.json          默认行为配置示例
gen_config.py          从设备清单生成 pkg / zip 内置配置
build.sh               编译通用二进制并签名
build_pkg.sh           构建 MT760-A.pkg / MT760-B.pkg
package.sh             构建 rapookeys-deploy.zip
clean_pkg.sh           清理 pkg 内的 AppleDouble 垃圾文件
windows-tray/          Windows 系统托盘工具（Python）
assets/readme/         README 视觉素材及可编辑源文件
rapoo_protocol.md      协议抓包逆向记录
安装包说明.md           面向使用者的安装文档
双机协同指南.md         两台机器的完整协同流程
```

</details>

---

## 声明与致谢

- 信道直切报文参考并实测验证自 [phreer.github.io — mouse-switcher-rapoo](https://phreer.github.io/2024/08/11/mouse-switcher-rapoo.html)。
- 本项目为非官方逆向工具，与雷柏（Rapoo）无任何关联，不提供任何形式的担保。如需二次分发请自行补充合适的开源许可证（如 MIT）。
