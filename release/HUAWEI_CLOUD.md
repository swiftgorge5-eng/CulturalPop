# V12 华为云部署

主入口为 [START_TRACK1.md](../START_TRACK1.md)。本版保留全部 MaaS 调用和图像结果校验，新增 `python -m cloud.server` 独立后端、网页演示和可选的 RDS for MySQL 知识清单读写。

主路径：华为云 Python 运行环境 + HTTPS 入口 → 独立后端 → 华为云 MaaS。无需 APIG 或 FunctionGraph。只有 MaaS API 不等于已有应用后端；必须落实运行资源与外部访问入口。

本机执行 `python -m cloud.server` 只验证示例交互，默认不会调用 MaaS，不算完成云部署。`--live --max-live-calls 10` 才允许真实调用；可能产生模型费用。Key 通过隐藏输入或后端机密环境变量读取。演示访问口令与 MaaS Key 分离。

RDS 接入见 [RDS.md](RDS.md)。原云函数方式仅作为 [可选旧路径](OPTIONAL_FUNCTIONGRAPH.md) 保留。

不宣称免费开发主机自带公网访问、不自动创建或购买资源、不用预设示例代替真实推理证据。必须在队伍账号核实免费资格、代金券适用产品与有效期、实际支付金额、HTTPS 与外部访问能力。没有可覆盖的资源时，无法同时承诺零支出和全部云端要求。
