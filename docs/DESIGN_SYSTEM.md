# 设计系统

## 新增或修改界面

- 从[设计令牌](../lib/design_tokens.dart)选取颜色、尺寸、字重、间距、圆角、透明度和动效。组件引用语义角色；跨组件共用的值归入共享令牌，单个图形的路径几何留在绘制器内。
- 界面使用 `LeafCupertinoTheme` 和 `LeafSemanticTokens`，阅读纸张使用 `LeafReaderSemanticTokens`。通过语义色区分正文、次要文字、禁用与破坏性操作。选中、错误和删除必须有文字、形状或语义提示。
- 复用[通用组件](../lib/leaf_visual.dart)中的 `LeafIcon`、`LeafSpacing`、`LeafTypography` 和 `_bookPanel`。`LeafIconMetrics` 提供 `auxiliary`、`inline`、`toolbar` 三档。点击控件遵守 [BookGlassTokens](../lib/book_glass_tokens.dart) 的 `minimumHitExtent`，图标按钮提供可读标签，装饰图形排除出语义树。
- 新增或修改动画使用 `LeafMotionTokens` 和 `LeafPrimitiveMotion`。菜单进入使用 `BookGlassTokens.disclosureCurve`，退出使用反向曲线。弹簧交互允许中断和反向，保留位置与速度。减少动态效果时跳过非必要动画并完成状态切换。
- [图标线宽](../lib/leaf_visual.dart)、[菜单时长](../lib/selection_glass.dart)、[封面比例](../lib/shelf/shelf_cover_art.dart)、[面板高度](../lib/shelf_covers.dart)及[档案分割线透明度](../lib/stats/stats_archive_tokens.dart)仍有局部取值。改动对应样式时先复用或补充令牌；单纯提取令牌须保持原有外观。

## 页面与组件

| 区域 | 交互和视觉约束 |
|---|---|
| 布局 | 使用安全区和键盘内缩。窄屏或大字号下让标签换行、控件纵排或容器滚动，保持主要操作可达。数字列等宽对齐。 |
| [书架](../lib/shelf/shelf_view.dart) | 封面保持纵向比例，使用 `LeafShelfComponentTokens` 的圆角和阴影。标题、进度与集合分层显示。 |
| [停靠栏](../lib/dock.dart) | 入口等宽，选中态与空闲态使用不同语义角色；内容区预留停靠栏空间。按压缩放尊重减少动态效果。 |
| [字体管理](../lib/font_management_page.dart) | 导航、分类和说明使用 `defaultAppFontFamily`；字体样本使用该行字体，正文预览应用阅读字体。 |
| [阅读页](../lib/reader/reading.dart) | 正文使用不透明纸张。正文墨色、页脚、书签、链接和高亮按纸张亮度派生；更改高亮外形不得改变字符命中范围或分页。 |
| [书签](../lib/reader/bookmarks_gestures.dart) | 下拉预览与已保存丝带共用几何，右缘与正文对齐。预览不写入页面纹理或持久记录。 |
| [批注浮层](../lib/annotation_glass.dart) | 选区菜单避让选区、安全区和键盘；笔记编辑区区分保存与取消，只有保存才返回修改。 |
| [统计](../lib/stats/stats_view.dart) | 图表、列表与详情使用同一统计投影。时长决定柱长或热力等级；缺失数据与零值分别呈现。 |

## 材质与反馈

| 组件 | 实际启用与降级条件 |
|---|---|
| [阅读器玻璃](../lib/selection_glass.dart) | `_readerGlassRefracts` 要求原生采样可用、未启用高对比和降低透明度；否则使用回退表面。 |
| [停靠栏玻璃](../lib/dock_glass.dart) | 降低透明度时使用实色；其他情况按原生能力选用原生或[兼容着色器](../shaders/dock.frag)。高对比改变空闲项颜色，仍允许采样。 |
| [卷页](../lib/reader/reading_turn.dart) | `_wantsCurl` 要求卷页模式且允许动画；`_hasCurlPair` 还要求布局、[着色器](../shaders/turn.frag)和两页有效纹理。高对比和降低透明度不参与判断。内存压力时保留当前页与固定纹理。 |

玻璃只处理背景。材质或纹理不可用时，正文和前景控件保持完整可读。面板拖拽与内部列表滚动不得同时消费同一次位移。

触觉开关与动画开关独立。翻页完成、书签首次越过阈值、批注保存成功时分别反馈；取消、重建和逐帧更新不触发确认。主路径不可用或失败后才允许串行回退，同次动作禁止叠加生效。接口见[反馈契约](API.md)，验收见[验证矩阵](TEST_FILES.md)。
