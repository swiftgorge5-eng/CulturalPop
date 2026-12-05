# V12：赛题一交付与部署入口

本版保留 V11 鸿蒙原生界面、本机 OCR、逐次云授权和 MaaS 图像分析，新增独立 Python 后端与网页技术演示。主部署路径不需要 APIG 或 FunctionGraph。它们是原架构的选型，不是本版的安装前提。

**当前是可验证的源码交付，不是“全部参赛要求已完成”的证明。** 未接入你的华为云账号，没有开通资源、真实推理、部署公网地址、签名安装或提交赛事材料。是否满足全部要求必须用正式题面和最终运行证据核对；本包不把本机预览算成云上部署。

## 已有华为云资源时

[赛题一最小部署和验收](release/DEPLOY_MINIMUM.md)：一套已有 Python 托管/HTTPS、现有 MaaS 与按题面需要的 RDS，附服务配置与可运行验收。

## 最少操作入口

你只需在码道打开本文件夹，把 `OPEN_FIRST.txt` 中的一句话发给码道。码道负责读取要求、检查免费资源、安装依赖、修改配置、执行测试并部署；登录、真实密钥输入与必要授权由队伍完成。不能承诺一次对话自动拿到免费资源或完成需人工批准的步骤。

不是为了省服务数量而增加你搭服务器的工作：若原 FunctionGraph + APIG 方案已被比赛资源覆盖且操作更少，可继续采用。FunctionGraph 本身有月度免费请求/执行额度，但不能据此推断整条链路免费；新账号不能依赖已经下线的 APIG 共享版。

## 1. 现在在 CodeArts 中操作

解压整个工程，在 **CodeArts 码道代码智能体** 中打开 `CulturalPop_HarmonyOS`，将 `CODEARTS_TASK.md` 的内容交给码道。不要只把源码传到 ModelArts 或 MaaS：MaaS 是模型接口，不是本工程应用托管服务。

码道的真实开发、修复、测试和部署操作记录需由队伍保留。本包不能替代“实际使用码道”的要求。不要仅用传统 CodeArts IDE/Repo/Build 的记录冒充码道代码智能体记录。

## 2. 先验证包，不产生本包发起的模型费用

Windows 终端运行：

```powershell
python -m pip install -r cloud/requirements.txt
python -m cloud.server
```

打开 `http://127.0.0.1:8000/`，选择字卡、地区并点击灯泡。默认预览模式不会请求 MaaS，即使机器原来设置了启用变量。网页明确标明示例文案与位置，不作为 AI 识别结果。这一步验证交互，**不算完成云部署**。

## 3. 完成真实华为云链路

需要一个可运行 Python 的**华为云环境**与外部可访问的 HTTPS 入口。可使用队伍已有资源，或经过控制台确认可用且费用完全被覆盖的试用/比赛资源。不能保证你的账号有免费资格。免费开发主机也可能只允许内部访问；只有远程桌面或 Notebook 内部预览不等于评委能访问的 Demo。

在已确认可用的云环境上传此包，安装依赖，运行：

```sh
python3 -m cloud.server --live --max-live-calls 10
```

终端会隐藏输入 MaaS Key。Key 只在服务器进程内存中，不能填到网页或鸿蒙客户端。按 Ctrl+C 停止。每次启动最多允许 10 次真实分析尝试（失败也可能消耗模型费用）；这不是人民币额度限制，也不是账户级限额，重启会重置。

让已有 HTTPS 反向代理转发到 `127.0.0.1:8000`，同时代理 `/`、`/app.js`、`/samples/*`、`/config`、`/privacy`、`/healthz`、`/v1/analyze`，不要剥离 `Authorization` 请求头。只在平台明确要求容器监听全部接口时增加 `--host 0.0.0.0`；不要将明文 8000 端口直接向公网开放。此服务适用于受限赛事演示，不是面向真实儿童开放的生产服务。

网页输入服务器打印的**临时演示口令**，选择合成图片，逐次确认后点真实分析。拿到模型名、请求号和泡泡后，对应核查 MaaS 调用记录及实际账单。服务只提供有限合成样本的网页演示；真实拍照流程保留在鸿蒙 App。

若需接 App，在受保护的个人构建副本中填 `Release.ets`：`CLOUD_ANALYZE_URL` 为 `https://你的域名/v1/analyze`，`CLOUD_ACCESS_TOKEN` 为临时演示口令；`PRIVACY_POLICY_URL` 为队伍补全并发布的正式隐私政策。网页的演示说明不能代替正式儿童应用隐私政策。保留客户端 HTTPS 校验、逐次授权与人脸拦截。客户端演示口令不是长期鉴权方案；面向公众发布时应换成用户登录和短期会话凭证。

## 4. RDS 服务关联

本包已提供 RDS for MySQL 的文化知识清单读写路径，见 `release/RDS.md`。**未开通、未连接，不能写“已用 RDS”**。默认读取随包 JSON，便于不花钱验证。若正式题面要求关联数据库等云服务，应在免费权益/代金券足够覆盖时接入 RDS，并保留真实连接和码道 Skills 操作记录。不要用本机 JSON/SQLite 冒充 RDS。

## 5. 费用与参赛完成条件

- APIG、FunctionGraph：主路径不需要新增开通。
- 应用托管、HTTPS、公网、RDS、模型调用：都有各自资源条件；本包不自动购买，也不承诺零费用。免费资格、代金券适用产品与有效期以队伍账号为准。
- 没有可用免费资源/代金券，又拒绝所有支出时，不能保证完成含云上部署在内的全部要求。需要组委会资源支持，或先获得可覆盖的权益。
- 最终逐项对照 `release/TRACK1.md`：码道实际使用、云服务关联、华为云部署与在线 Demo、材料与视频、相应阶段开源。源码只是其中一部分。

官方参考：

- 大赛入口：https://e.huawei.com/cn/talent/#/ict/innovation-details?zoneCode=027425&zoneId=98269700&compId=85132021&divisionName=%E4%B8%AD%E5%9B%BD%E5%8C%BA&type=C002
- MaaS：https://support.huaweicloud.com/qs-maas/qs-maas-0001.html
- 图像理解：https://support.huaweicloud.com/model-call-maas/model-call-011.html
- 开发者空间免费环境与适用范围：https://support.huaweicloud.com/devg-hdspace/devg-hdspace.pdf
- 开发主机公网访问限制：https://support.huaweicloud.com/hdspace_faq/hdspace_faq-pdf.pdf

- FunctionGraph 免费额度：https://support.huaweicloud.com/price-functiongraph/functiongraph_00_0012.html
- APIG 共享版已下线与计费：https://support.huaweicloud.com/price-apig/apig_08_0003.html
