# 星屿剧场 I6–I8 实施

## Goal

完成 I6 在线发现与红果体验、I7 手机遥控增强、I8 视觉与可访问性细节，并以公开 CI 验证。

## Scope

- I6 覆盖缓存/刷新状态、失败重试、详情返回、稳定 ID 焦点和红果错误路径。
- I7 覆盖当前分集/来源/phase/错误/保存状态反馈、配对恢复和过期命令保护。
- I8 覆盖现有 21 张 golden 的焦点、窄横屏、加载/空态/错误语义和可访问性回归。

## Constraints

保持红果公开数据和首集试看边界，不使用 Cookie、账号、签名执行或挑战绕过。保持媒体 URL 不进入片库，继续使用 episode ID、generation、session 和 phase。不要安装系统组件，不增加原生鸿蒙工程，不把 CI 当作实机验收。

## Acceptance criteria

- [ ] I6 的缓存、刷新、失败重试、详情返回和稳定焦点有回归测试。
- [ ] I7 的协议、网页、Dart 和 widget 行为保持 session/generation 校验并有回归测试。
- [ ] I8 的关键状态和三档尺寸 golden 继续通过，焦点不会进入隐藏层，关键按钮有稳定语义。
- [ ] 公开镜像 allowlist、source fingerprint 和 mirror verifier 通过。
- [ ] 公开 CI format、analyze、offline、golden 和对应 live 检查通过。
- [ ] Android、鸿蒙和本机 Windows 未验收事项继续明确记录。

## Out of scope

- I9 真实设备安装验收单独处理。
- 不重新实现 I4/I5 已完成的 owner reset 和 release-pair 逻辑，除非 I6–I8 修改触及其契约。

## Open questions

无阻塞问题。具体 UX 取舍依据现有组件和测试实现。
