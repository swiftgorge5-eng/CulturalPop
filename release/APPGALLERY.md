# 上架华为应用市场

## 发布包与签名

1. 用开发者账号进入 AppGallery Connect，创建或关联正式 HarmonyOS 应用，核对应用名称、发布主体、包名、版本号、设备类型。
2. 通过 [CodeArts Build 的 HarmonyOS 构建步骤](../README.md#在-codearts-构建) 执行 `sh scripts/build_codearts.sh release`。HarmonyOS 提审交付物是 Release `.app`。
3. 用发布主体在 AppGallery Connect 准备发布证书和 Profile，按官方签名指导给构建任务配置签名。证书和密码通过队伍的受控构建配置提供。
4. 在提审前完成真机安装和拍照、相册、返回、单句、失败恢复、不同方向照片和网络异常验证。对云端路径同时复核费用限额、授权提示、处理声明与日志。
5. 在开发者中心提交适用于发布地区的图标、真机截图、简介、隐私声明、年龄分级和所需主体／资质材料。面向中国大陆时按官方页面核对应用备案要求。

华为官方参考 [发布和签名](https://developer.huawei.com/consumer/cn/doc/HarmonyOS-Guides/ide-publish-app/) · [应用上架准备](https://developer.huawei.com/consumer/cn/doc/App/agc-help-release-app-prepare-0000002306311921/) · [隐私声明配置](https://developer.huawei.com/consumer/cn/doc/app/agc-help-release-app-privacy-state-0000002278878296/) · [发布向导](https://developer.huawei.com/consumer/cn/doc/app/agc-help-release-app-guide-0000002287176372/)

## 应用市场文案草稿

**名称** 世界悄悄话 CulturalPop

**一句话简介** 拍下陌生场景，点开照片下的泡泡，读一句文化解释。

**详情** 世界悄悄话为孩子和陪伴他们的成人提供一段平静的文化探索体验。拍照或选图后，孩子可以按自己的节奏点开下方的文化泡泡，阅读一句解释，并在照片中查看对应位置。证据不足时，页面会说明这里暂时没有可靠的线索。应用默认提供本机处理，启用华为云方式后需逐次确认。

**应用图标** `AppScope/resources/base/media/app_icon.png`

依据最终部署和真机表现更新文案。使用 [隐私声明草稿](PRIVACY_DRAFT.md) 时，需由发布主体填写运营者、联系方式和实际数据处理信息。
