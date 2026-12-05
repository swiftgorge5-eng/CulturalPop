# 连接已存在的华为云 RDS for MySQL

仅当队伍已有实例或明确有可覆盖费用的权益时进行；本脚本不创建云实例、不购买资源。连通 RDS 才能作为实际关联服务证据。RDS 不是本机预览的前提，是否必须使用及需哪种服务组合以正式题面为准。

在与 RDS 可连通的后端环境中安装 `python -m pip install -r cloud/requirements-rds.txt`。按账号侧 RDS 连接说明下载并核验 CA 证书，配置后端机密环境变量 `RDS_HOST`、`RDS_PORT`（默认 3306）、`RDS_DATABASE`、`RDS_USER`、`RDS_PASSWORD`、`RDS_SSL_CA`（本机证书绝对路径）。证书验证和主机名校验保持开启。不把密码放进命令行参数、客户端或仓库。

由有建表和插入权限的初始化账号运行 `python -m scripts.seed_rds`，将当前审核过的文化清单版本写入 `culturalpop_catalog`。运行账号只需该表 SELECT 权限。初始化后替换为只读账号，设置 `CULTURALPOP_CATALOG_SOURCE=rds`，再启动服务器。后端启动时从 RDS 读取清单，严格检查版本与随包审核版本一致；连接失败、条目缺失或内容不同会终止启动，不会偷偷回退本机数据。

默认 `CULTURALPOP_CATALOG_SOURCE=local` 是本机 JSON 模式，不算 RDS 已接入。更新知识清单应先变更源码版本、同步 ArkTS 与授权版本、审核，再初始化新的数据库版本，不直接在表里自由修改文案。

验收需保存：RDS 控制台实例信息（隐去凭据）、码道/Skill 真实关联操作、初始化成功与后端成功启动日志、单图请求及数据库侧相应可用连接证据。不得提交密码或真实儿童照片。
