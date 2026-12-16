# P4 电视首页视觉校准

2026-12-14 · b66c136 / 5ade85c

对照 1264×681 参考图，调整横幅遮罩、图片裁切和按钮。自动化覆盖 1264、750、640、375 四档宽度，检查横幅原点 (60.5,121)、大小 1143×246、两按钮和六张海报顶边约 433。dist/visual/stages/compare.html 支持滑动对比，1370 与 390 两档浏览器已试。素材来源见 app/PHOTOS.md。片名、图片和字体有差异，其余页面缺少同版原图。

本地验证使用 Flutter 3.50.3 和 Dart 3.14.3。17 个文件格式通过，静态分析零问题，完整测试 52 项通过。记录见 .toolchain/final-suite.log。

本次实施已验收。提交 5ade85c 的双端 CI 49193042167 通过。详见 dist/5ade85c/验收报告.md。

字体采用 NotoSansSC 和 MaShanZheng，许可见 app/assets/fonts/*-OFL.txt。
