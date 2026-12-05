> 这是可选的旧 FunctionGraph 部署路径，需要相应云资源，不是 V12 的主路径。随包不再包含旧预编译云函数 ZIP；若选择此路径请用 scripts/package_cloud.py 重新构建。

# 华为云联调与部署

这版在华为云 MaaS 标准 API V2 调用 `deepseek-v4.1-flash-1017`。每张图发起一次图像理解请求。模型生成候选框、可见证据和一句儿童友好的解释。FunctionGraph 检查结构、坐标、场景地区和文本，给客户端传验收过格式的解释和坐标。真实场景的文化准确性、定位效果和儿童体验仍需评测。

## 先跑通一张图

1. 在队伍的华为云中国站账号进入 **西南-贵阳一 → MaaS → 模型推理 → 在线推理 → 预置服务**。开通 **DeepSeek-V4.1-Flash-1017** 并创建 MaaS API Key。有权限提示时按控制台完成委托授权。模型调用按实际用量计费。[开通文档](https://support.huaweicloud.com/qs-maas/qs-maas-0001.html)
2. 创建 FunctionGraph **事件函数**，运行时选择 **Python 3.12**，架构选择 **x86_64**。上传本目录的 `CulturalPop_FunctionGraph.zip`，入口填 `index.handler`，函数超时设为 30 秒。[Python 运行时说明](https://support.huaweicloud.com/devg-functiongraph/functiongraph_02_0502.html)
3. 在函数配置中设置 `CULTURALPOP_CLOUD_ENABLED` 为 `true`，将 MaaS API Key 存入名为 `MAAS_API_KEY` 的加密环境变量。函数通过 Python 的 `context.getUserData` 读取密钥。[环境变量说明](https://support.huaweicloud.com/usermanual-functiongraph/functiongraph_01_0154.html)
4. 在函数详情的 **代码 → 测试** 创建测试事件，粘贴本目录 `MAAS_TEST_EVENT.json` 的全部内容，运行一次。样例为「おみくじ」字卡，来源是项目内合成图。这个线索没有收录进本机知识库。整个测试在控制台跑，真机和 APIG 可以留到下一阶段。[在线调试说明](https://support.huaweicloud.com/usermanual-functiongraph/functiongraph_01_0302.html)

检查返回里的 `statusCode`。若为 200，解析其中的 `body`，检查 `model`、`requestId`、`status` 与 `bubbles`。期望 `status` 为 `ok`，至少有一个 `live_1`、`live_2` 或 `live_3`，文案简要解释神社的小纸签，候选框落在字卡线索附近。模型也可能返回 `no_reliable_information`，须如实保留结果。用 `requestId` 匹配函数日志里的 `providerCompletionId` 与 `usage`，作为实际调用证据。

| 测试结果 | 优先核对 |
|---|---|
| HTTP 503，日志阶段为 `model_configuration` | 函数启用值、密钥变量名及模型预设 |
| HTTP 503，日志 `providerHttpStatus` 为 401 或 403 | Key、模型开通状态、账号委托授权、地域 |
| HTTP 503，日志 `providerHttpStatus` 为 429 | MaaS 调用配额和限流 |
| 日志为 `model_output_shape` 或 `model_incomplete` | MaaS 回复结构或终止原因，本次为服务失败 |
| 返回 200，`status` 为 `no_reliable_information` | 模型未返回足够有效的线索，继续人工看测试图片和已脱敏的结果 |

## 接到鸿蒙真机

在已可用的 APIG 网关开放 `POST /v1/analyze`，代理到该函数。保持原始路径、方法及请求体。比赛测试入口用队伍受限网络与配额约束，部署侧配置访问范围和流控。配置访问日志时避免记录请求体和凭据。可选的 `GET /healthz` 只检查配置状态。将 APIG 的 HTTPS 入口和可访问的隐私政策 URL 填进 `entry/src/main/ets/config/Release.ets`，再按 [CodeArts 构建步骤](../README.md#在-codearts-构建) 生成用于真机的调试包。旧 App 和新后端需要一起升级。完成后可将 `CULTURALPOP_CLOUD_ENABLED` 改回 `false` 以暂停调用。[APIG 代理事件](https://support.huaweicloud.com/usermanual-functiongraph/functiongraph_01_0399.html)

| 函数环境变量 | 默认值与用途 |
|---|---|
| `CULTURALPOP_CLOUD_ENABLED` | 需显式设为 `true` 才可调用 |
| `MAAS_API_KEY` | Huawei MaaS Key，存于后端加密配置 |
| `MAAS_MODEL` | 默认 `deepseek-v4.1-flash-1017`，此版校验该参数 |
| `MAAS_CHAT_URL` | 默认 `https://api.modelarts-maas.com/v2/chat/completions`，此版校验该地址 |
| `CULTURALPOP_CONSENT_VERSION` | 默认与随包知识清单版本一致 |

从项目根目录运行 `python scripts/package_cloud.py` 可以重建部署包。[MaaS V2 参数](https://support.huaweicloud.com/model-call-maas/model-call-019.html) · [图像理解请求](https://support.huaweicloud.com/model-call-maas/model-call-011.html)

## 接口与评测

`POST /v1/analyze` 仍接收 `jpeg`、`context`、`consentVersion`。成功响应包含 `requestId`、`mode: live`、`model`、`status` 与 `bubbles`。每个泡泡仅含 `id`、归一化 `bbox` 与 `displaySentence`。FunctionGraph 日志记录脱敏请求号、MaaS 完成 ID、耗时、模型和 Token 用量。图片、识别文字、候选证据、文案和密钥均不进入函数业务日志。

```text
python scripts/evaluate.py
python scripts/evaluate.py --endpoint https://<队伍测试域名>/v1/analyze --allow-live --case fortune_jp
python scripts/evaluate.py --endpoint https://<队伍测试域名>/v1/analyze --allow-live --output release/live-eval.json
```

第一条仅核对样例文件。第二条执行一张知识清单外的字卡。第三条评测随包的九个合成场景。脚本统计格式有效率、定位和延时，并输出请求号。解释是否文化准确、孩子是否看得懂，需要人工单独复核。若采集到该批次的实际账单，可传 `--billed-cny` 计算成功请求平均费用。
