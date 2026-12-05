# 世界悄悄话 CulturalPop

**V12 赛题一入口：** 先看 [START_TRACK1.md](START_TRACK1.md)，再看 [START_CODEARTS.md](START_CODEARTS.md)。本版新增独立后端和网页演示，主部署路径不需要 APIG、FunctionGraph；华为云部署与模型费用取决于账号实际资源。

CulturalPop 是一套面向孤独症儿童的文化探索应用。儿童页打开后铺满取景画面，快门、相册和地区浮在底部。拍照或从系统相册选图后，有可靠线索时，照片中的对应区域会被细框标出，带灯泡图标的玻璃泡泡直接出现在这些位置。点开泡泡，一句半透明解释从原位轻轻浮现，泡泡的位置保持固定。空间不足时，解释卡在泡泡上方展开。照片、家长空间和隐私设置也可从顶部的「更多」访问。

快门、浮层按钮和结果卡使用 API 12 可用的 ArkUI 背景模糊。结果卡让照片色泽透过磨砂卡面，正文保持深色。开始识别时，取景边缘缓慢亮起一次。识别完成、取消、失败或没有线索时，高光淡出。该效果使用页面状态驱动，兼容本工程的 API 12 构建目标。

## 在 CodeArts 二次开发

1. 解压整个 ZIP。
2. 在华为云码道 CodeArts IDE 选择 **文件 → 打开项目**，选中同时包含 `AppScope`、`entry`、`cloud` 和 `build-profile.json5` 的 **CulturalPop_HarmonyOS** 目录。
3. 在码道里编辑 ArkTS 界面或云端代码。图像分析部署在队伍的华为云账号中。原生编译交给 CodeArts Build 的 HarmonyOS 构建环境。

华为官方文档 [CodeArts IDE 打开项目](https://support.huaweicloud.com/intl/zh-cn/usermanual-codeartsagent/codeartsagent_ug_0002.html) · [CodeArts Build 的 HarmonyOS 构建](https://support.huaweicloud.com/usermanual-codeci/codeci_ug_0115.html)

| 要改什么 | 文件 |
|---|---|
| 相机主屏、下方文字泡泡、地区和隐私界面 | `entry/src/main/ets/pages/Index.ets` |
| 家长入口、统计面板、记录开关和清除 | `entry/src/main/ets/components/ParentDashboard.ets`、`services/ParentAccess.ets`、`services/FamilyJournal.ets` |
| 页内相机授权、实时取景、拍照和相机释放 | `entry/src/main/ets/services/InlineCamera.ets` |
| 相册选图、JPEG 解码、照片内存生命周期 | `entry/src/main/ets/services/Photos.ets` |
| 端侧 OCR、单次授权后的人脸拦截和云端请求 | `entry/src/main/ets/services/Analysis.ets` |
| 解释筛选与图像坐标映射 | `entry/src/main/ets/domain/Discovery.ets` |
| 文化条目、适用边界和可核对来源 | `knowledge/catalog.json` |
| 共享 MaaS 分析核心，独立服务入口为 `cloud/server.py` | `cloud/index.py` |
| 云端地址和隐私政策地址 | `entry/src/main/ets/config/Release.ets` |
| 验证方法、华为云部署和应用市场上架 | `release/` |

修改知识库后运行 `python scripts/sync_catalog.py`，将同一份知识清单同步到 ArkTS。重新打包云函数时也会带入最新版知识清单。给云端增加有专门证据约束的参考条目时，同步更新 `cloud/index.py` 的 `PROMPT_CUES` 和评测样例。

## 在 CodeArts 构建

将工程根目录纳入队伍的 CodeArts Repo，使 `AppScope` 和 `entry` 直接位于仓库根目录。然后在 **CodeArts Build → 图形化构建** 选择仓库和分支，添加 **HarmonyOS 构建** 步骤，工具版本选择 **HarmonyOS-5.0.0-API12**。其中的命令从工程根目录运行。

调试包构建命令：

```text
sh scripts/build_codearts.sh debug
```

发布构建使用 `sh scripts/build_codearts.sh release`。编译任务使用仓库自带或执行机提供的官方 Hvigor。账号需要有 CodeArts Build 和可用执行机。生成可安装的 HAP 或可提审的 APP 时，需在构建任务中配置相应的 HarmonyOS 签名。开发期包名预设为 `com.culturalpop.whisper`。发布步骤见 [应用市场上架](release/APPGALLERY.md)。

## 两种分析方式

首次进入取景页时，鸿蒙会询问相机权限。拒绝后仍可使用相册。拍摄只产生用于当前页面的内存图像。云端入口未配置时，拍摄或选图后自动尝试本机识别。配置云端后，可在照片下方选择处理方式，华为云按次确认。

- **本机处理** 默认可选，调用设备 Core Vision Kit OCR，用图中文字的坐标和有限的文化清单锚定泡泡。
- **华为云** 通过 HTTPS 连接部署在华为云的独立 Python 后端，再调用 ModelArts MaaS 图像理解。配置服务地址及隐私政策地址后，华为云成为拍照后的主操作。监护人逐次确认，设备先检查人脸存在情况，再传去除原始 EXIF 的低分辨率副本。失败与无可靠信息分别显示。

知识库当前有 5 个受约束场景，覆盖美国道路、东京居酒屋、日本神社和澳大利亚聚会。云端用华为云 MaaS V2 的 `deepseek-v4.1-flash-1017` 看图、定位并现场写一句解释。知识清单提供参考和地区边界，未收录场景有独立路径。后端筛查模型给出的可见证据、坐标和文案格式，文化准确性待真实评测。先用 [控制台单图联调](release/HUAWEI_CLOUD.md#先跑通一张图) 验证 MaaS，再接鸿蒙真机。查看 [赛题一交付映射](release/TRACK1.md) 与 [华为云部署](release/HUAWEI_CLOUD.md)。

赛题侧以报名页正式题面为准。主链路为 HTTPS → 独立 Python 后端 → MaaS；RDS for MySQL 可作为文化清单存储。APIG/FunctionGraph 仅保留为可选旧部署路径。云入口和正式隐私政策地址默认留空，部署核验后再填写。

## 家长空间

儿童页顶部的 **家长** 按钮会唤起鸿蒙系统锁屏密码验证。验证通过后可查看当前设备的 7 天或 30 天记录，家长可在 **数据管理** 手动开启、停止或确认清除。首次安装默认关闭，锁屏密码由系统验证。

- 每次成功分析并在前台显示至少一个泡泡记为一轮。点开任意泡泡记为该轮有点击，同一轮重复点击不增加轮次。
- 首次点开用时从泡泡显示起累计，切到隐私菜单、家长空间或后台时暂停。在已点开的轮次中统计中位数。
- 记录仅存本机，保留最近 30 天、最多 300 轮。持久化字段是日期和首次点开的累计毫秒数，未点开用状态值表示。

## 验证

```text
node --test tests/*.test.mjs
python -m pip install -r cloud/requirements.txt
python -m unittest discover -s tests -p test_*.py -v
python scripts/evaluate.py
```

纯逻辑测试需要提供 `stripTypeScriptTypes` 的 Node.js 22.13+。云函数测试使用 Python 3.12 和 Pillow。随包提供 9 条合成场景评测用例及实测脚本。验证状态和剩余事项见 [验证记录](release/VERIFICATION.md)。
