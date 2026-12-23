# Book 设计系统

本文件定义 Book 的视觉规则、语义与使用方法。**具体数值以设计令牌源码为唯一事实来源**：`lib/design_tokens.dart`（原始、语义与共享组件令牌）、`lib/leaf_visual.dart`（兼容别名与图标系统）以及下文列出的各领域组件令牌文件。本文不重复维护数值表；新增或修改视觉属性时先改令牌，再更新使用方与本文的规则说明。

## 视觉设计原则

1. **编辑式极简**：以纸张、留白、清晰的文字层级和单一强调色组织信息；容器、阴影、渐变只服务于分组、层级、状态或交互，不做无功能装饰。
2. **Cupertino 原生体验**：应用以 Cupertino 组件族为基础，遵循系统字体、圆角面板、触感反馈、安全区与动态颜色解析；Android 上保持同一套 Cupertino 视觉语言。
3. **层级先于装饰**：正文、次要信息、禁用态与分割线使用语义角色区分；选中态、错误态与破坏性操作必须可辨识，不依赖颜色单独传达状态。
4. **可读、可达、可操作**：保证对比度、文本缩放、语义标签与触控目标；尊重系统“减少动态效果”“高对比度”与 Book 的“降低透明度”设置。
5. **离线与静态内容边界**：设计系统只服务本地静态文本阅读、标注、统计与设置，不引入运行时联网、脚本、动态加载或外部链接能力。
6. **数据先于样式**：纸张索引、高亮颜色索引、书签与批注锚点是持久化数据，视觉重构不得改变其顺序、取值或含义。

## 设计令牌分层与源码索引

### 三层架构

| 层级 | 职责 | 唯一来源 |
|---|---|---|
| Primitive Tokens | 原始色值、间距、圆角、尺寸、字号/字重、动效时长/曲线/弹簧、透明度、描边、阴影与材质参数 | `lib/design_tokens.dart` 的 `LeafPrimitive*` |
| Semantic Tokens | 背景、表面、正文/次要/禁用文字、强调、分割线、轨道、选中态、错误/破坏性、遮罩、导航态，以及阅读纸张主题映射 | `lib/design_tokens.dart` 的 `LeafSemantic*`、`LeafReaderSemanticTokens`、`LeafThemeTokens`、`LeafCupertinoTheme` |
| Component Tokens | 阅读器、高亮、书签、书架、导航栏/停靠栏、统计页等组件专属属性 | `lib/design_tokens.dart` 的 `Leaf*Tokens`；领域局部令牌见下表 |

### 维度与入口

| 维度 | 令牌/源码入口 | 说明 |
|---|---|---|
| Color | `LeafPrimitiveColors`、`LeafSemanticTokens`、`LeafSemanticCupertinoColors`、`LeafReaderSemanticTokens`；各领域 `_*Tokens` | 区分原始色、固定明暗语义调色板与跟随系统的 `CupertinoDynamicColor` |
| Typography | `LeafPrimitiveTypography`、`LeafTypography`；`lib/reader/reading_layout.dart` | 全局标题/面板标题/操作/分节样式与等宽数字；阅读器排版比例与阅读样式键独立 |
| Spacing | `LeafPrimitiveSpacing`、`LeafSpacing` | 统一间距刻度、页面边距与触控目标基准 |
| Radius | `LeafPrimitiveRadius`、`LeafRadius` | 面板、浮动层、选区菜单、编辑器与胶囊圆角 |
| Elevation | `LeafPrimitiveElevation`、`LeafElevation`、`BookGlassTokens` | 面板/遮罩/封面/玻璃阴影与屏障色 |
| Motion | `LeafPrimitiveMotion`、`LeafMotionTokens`、`LeafMotion`、`BookGlassTokens` | 时长、曲线、弹簧、按压透明度与缩放 |
| Haptics | `LeafHapticTokens`、`LeafHapticIntent`、`LeafHapticStrength`、`LeafHapticPolicy` | 语义事件到上游触觉类型与回退预设的映射、重复触发冷却、强度档位与试听策略；不重复定义上游波形 |
| Opacity | `LeafPrimitiveOpacity` | 按压、禁用、高对比分割线、玻璃薄层与高光叠加 |
| Size | `LeafPrimitiveSize`、`LeafIconMetrics` | 图标尺寸、最小触控/命中尺寸、停靠栏与封面比例 |
| Stroke | `LeafPrimitiveStroke` | 发丝线、分割线、线性图标与书签/下划线描边 |
| Material | `LeafGlassTokens`、`LeafPrimitiveMaterial`、`BookGlassTokens`、`lib/book_native_glass.dart` | 原生液态玻璃参数、兼容降级路径与可访问性策略 |
| Icons | `lib/leaf_visual.dart`：`LeafSymbol`、`LeafIcon`、`LeafGlyph`、`LeafGlyphIcon`、`LeafCalendarDaysIcon`、`LeafIconTone` | 系统图标语义枚举、24 单位线性矢量路径与色调映射 |

### 领域组件令牌源码索引

| 领域/组件 | 源码位置 | 覆盖内容 |
|---|---|---|
| 阅读器共享组件令牌 | `lib/design_tokens.dart`：`LeafReaderComponentTokens`、`LeafHighlightTokens`、`LeafBookmarkTokens` | 纸张列表、选区、下划线、高亮索引、书签几何 |
| 翻页与书签绘制 | `lib/reader/reading_turn_painter.dart`、`lib/reader/bookmarks_painters.dart`、`lib/reader/bookmarks_gestures.dart` | 卷页边缘阴影、书签丝带路径、拉取预览透明度 |
| 阅读器浮层与玻璃 | `lib/annotation_glass.dart`（`_ReaderFloatingStyle`）、`lib/selection_glass.dart`（`ReaderGlassSurface`、`ReaderGlassRole`） | 浮动菜单前景/破坏/链接色、玻璃边框/阴影/纸面内缩 |
| 阅读器面板与弹层 | `lib/reader/reading_sheet_widgets.dart`、`lib/reader/reading_panel.dart`、`lib/reader/reading_render.dart`、`lib/reader/reading_selection.dart` | 面板、纸张选择、选区把手与高亮绘制 |
| 统计档案（单书） | `lib/stats/stats_archive_tokens.dart`（`_ArchiveTokens` 与档案专用语义色） | 档案背景/正文/禁用/线/轨道、阅读时长色阶与周末标签 |
| 统计当日页 | `lib/stats/stats_day_page.dart`（`_DayTokens`） | 当日页背景、正文、次要/弱化文字、强调层级、轨道与点/箭头 |
| 阅读目标 | `lib/stats/stats_goals.dart`（`_GoalTokens`） | 目标文字、弱化、蓝色强调、刻度、书脊、分割线与轨道 |
| 历史筛选弹层 | `lib/stats/stats_history_filter.dart`（`_HistoryFilterTokens`） | 弹层表面、文字层级、强调文本/填充、分段控件、搜索框、错误与几何 |
| 日期选择器 | `lib/stats/stats_date_picker.dart`（`_pickerSelection`、`_pickerSheetRadius`、`_pickerAccent` 等） | 选中填充、面板表面、分割线与动效 |
| 统计热力与图表 | `lib/stats/stats_summary_calendar.dart`（`_statsHeatLight`、`_statsHeatDark` 引用原始令牌）、`lib/stats/stats_charts.dart`、`lib/stats/stats_records_cards.dart`（`_favoritesCanvas`） | 日历热力五阶、图表墨色/柱形、收藏封面画布 |
| 停靠栏与导航 | `lib/shelf/app_shell.dart`、`lib/dock.dart`、`lib/dock_glass.dart`、`lib/design_tokens.dart` 的 `LeafNavigationTokens` | 导航激活/空闲色、停靠栏尺寸、玻璃实色回退、阴影与采样节流 |
| 书架与封面 | `lib/shelf/shelf_cover_art.dart`、`lib/shelf_covers.dart`、`lib/design_tokens.dart` 的 `LeafShelfComponentTokens` | 封面比例/圆角/阴影、艺术封面叠加渐变、书脊高光、面板高度 |
| 导入与通用反馈 | `lib/import_feedback.dart`、`lib/leaf_visual.dart`（`_bookPanel`、`_PanelDrag`） | 导入回执尺寸/阴影/节奏、面板屏障色与回弹弹簧 |
| 字体管理 | `lib/font_management_page.dart`（`_FontManagerTokens`） | 页面 24dp 基准边距、阅读预览字号/行高/字距、分类间距、66dp 字体行、51dp 字形预览、选中态与分割线；深色沿用应用语义色 |

局部令牌类保持在其所属 `part` 文件内，避免把绘制几何强行提升为全局 API；跨组件复用的值必须提升到 `lib/design_tokens.dart`。

## 类型安全令牌与主题机制

### 运行时使用方式

- **动态语义色（既有 UI 默认）**：使用 `LeafColors.*`、`LeafSemanticCupertinoColors.*` 配合 `resolveFrom(context)`，颜色随 `CupertinoTheme.brightnessOf(context)` 解析；系统语义角色直接复用 `CupertinoColors.label`、`separator`、`systemRed`。
- **固定明暗语义调色板**：需要在不依赖 `BuildContext` 时读取 `LeafSemanticTokens.light` / `.dark`，例如测试与新增令牌派生逻辑。
- **ThemeExtension**：`LeafThemeTokens` 继承 `ThemeExtension<LeafThemeTokens>`，包含 `variant`（`light` / `dark` / `reading`）、`semantic` 与 `reader`；`LeafThemeTokens.light`、`.dark`、`.reading(reader)` 提供预设，`LeafThemeTokens.of(brightness)` 按明暗选择。需要接入 Material `ThemeData.extensions` 时直接挂载该扩展；`lerp` 在明暗过渡中按阈值切换而不插值中间色，避免产生未经验证的中间视觉值。
- **CupertinoThemeData 桥接**：`LeafCupertinoTheme.data(brightness: ...)` 生成应用主题（`primaryColor` 与 `scaffoldBackgroundColor` 来自语义令牌）；`LeafCupertinoTheme.reader(tokens)` 生成阅读器局部主题（`primaryColor` 为链接色、`scaffoldBackgroundColor` 为纸张色、明暗由纸张亮度决定）。`lib/shelf/app_shell.dart` 使用前者，阅读器浮层按需使用后者或局部 `CupertinoTheme`。
- **兼容别名**：`LeafSpacing`、`LeafTypography`、`LeafColors`、`LeafRadius`、`LeafElevation`、`LeafMotion`、`LeafIconMetrics`、`BookGlassTokens` 以及 `bookDarkSurface` 等旧常量已改为引用令牌源码，名称与数值保持不变，避免大规模无意义改动。

### 浅色、深色与阅读主题映射

1. **应用外观**：`lib/book_appearance.dart` 中 `settings['appearance']` 为 `light`/`dark` 时覆盖系统；未设置时优先使用原生 `systemAppearance` 采样，退回 Flutter 平台亮度。`_appBrightness` 传入 `LeafCupertinoTheme.data`，同时驱动 `CupertinoDynamicColor`。
2. **固定语义映射**：`LeafSemanticTokens.light` 使用白色表面、品牌蓝强调、浅色分割线/轨道与浅色错误色；`LeafSemanticTokens.dark` 使用 `darkSurface` 背景、`darkSheet` 表面、`darkAccent` 强调、`darkText` 正文与深色轨道/分割线。映射保持既有层级，不通过反转亮度重新发明颜色。
3. **阅读主题**：`LeafReaderSemanticTokens` 按持久化纸张索引顺序提供六种预设（白、羊皮纸、浅绿、深灰、夜间、浅灰），并提供 `of(paper)` 按纸张亮度派生正文墨色、页脚墨色、书签色、链接色、选区色/选区洗色与下划线色。纸张或墨色判断阈值与原实现一致（以纸张亮度区分深色纸）。高亮标记由 `highlightMarkerFor(index, paper)` 统一计算：深色纸将持久化墨色按索引 alpha 混合到纸上，白纸直接使用浅色标记，其余纸张与纸色按固定比例插值。
4. **对比与高对比**：高对比模式下分割线使用正文色与固定 alpha；玻璃边框、玻璃降级与停靠栏空闲色按 `BookGlassTokens.highContrastOf(context)` 切换。不得仅为美观降低文本/背景对比。

## 字体与排版规范

- **应用字体**：默认使用随包开源字体思源黑体 / Noto Sans SC（`LeafNotoSansSC`，SIL OFL 1.1），中文界面通过 `flutter_localizations` 使用中文区域设置。用户可在「字体管理」切换内置字体或导入本地 `.ttf`/`.otf` 字体，所选字体通过 `LeafCupertinoTheme.data` 与 `DefaultTextStyle` 同步作用于全局 UI 与阅读页，缺字自动回退至 `LeafNotoSansSC` 与系统无衬线字体。全局排版角色使用 `LeafTypography`（标题、面板标题、操作、分节）与 `LeafPrimitiveTypography`（字号、字重、标题字距、等宽数字）。
- **字体管理页隔离**：字体管理页的导航、标题、分类、字体名称与辅助信息固定使用统一 UI 字体（`LeafNotoSansSC`），不继承当前阅读字体；阅读字体仅用于中文正文预览、英文数字预览与各字体行的「永和」字形，字形必须使用该行对应的真实字体族渲染。
- **等宽数字**：统计数值、时长、日期、进度和列表计数统一使用 `LeafTypography.numbers` 的表格数字特性，避免数字跳动。
- **阅读器字体**：`lib/reader_font.dart` 将样式键映射为字体族：默认 `noto-sans-sc`（及旧版 `pingfang-sc` 迁移）→ 随包 `LeafNotoSansSC`，`sans` → `sans-serif`，`serif` → `serif`，`custom:<sha256>` → 经 `FontLoader` 动态注册的私有目录自定义字体（回退链含 `LeafNotoSansSC` 与 `sans-serif`）。阅读器字号、行高、字距、词距、边距、段缩进、加粗由阅读设置控制，排版规则见 `lib/reader/reading_layout.dart`。
- **阅读器字号角色**：正文基准由用户设置的字号决定；标题、副标题、脚注编号、上/下标、罗马数字副标题、等宽代码块与表格使用相对比例与固定字重，不直接复用界面标题样式。标题/副标题行高与正文行高分离，避免挤压行间。
- **文本缩放与截断**：所有界面文本应响应 `MediaQuery.textScalerOf(context)`；布局空间不足时使用换行、`Flexible`/`FittedBox` 或渐进布局，不截断必要状态。章节名、标题等单行标签使用省略号时需保留语义标签；书库进度标签使用专用 `shelfProgressLabel` 保留系统字体的升降部空间。
- **数字与时间文案**：统计、历史、目标与导出使用统一时长格式函数与 `LeafTypography.numbers`；不要为单个页面单独定义字体或数字格式。

## 图标、组件与布局规范

### 图标

- **语义图标**：优先使用 `LeafSymbol` 枚举（统计、搜索、导入、更多、集合、目录、高亮与批注、书签、设置、关闭、回到阅读处、复制、下划线、阅读目标等），通过 `LeafIcon` 渲染并传入可读 `semanticLabel`。
- **线性矢量图标**：`LeafGlyph` 以 24 单位网格绘制高亮、下划线、书签、复制、集合、搜索、添加、更多；`LeafCalendarDaysIcon` 提供日历入口。线条使用圆头圆角描边，粗细由 `LeafPrimitiveStroke` 控制。
- **尺寸与色调**：使用 `LeafIconMetrics`（辅助、行内、工具栏、突出）与 `LeafIconTone`（继承、主要、次要、强调、禁用、破坏性、阅读墨色）。图标默认继承前景色，禁用态使用系统三级标签色，强调态使用品牌色；不要用纯黑/纯白绕过语义角色。
- **无障碍**：纯装饰图标使用 `ExcludeSemantics`；可点击图标至少有文字标签或可访问语义；自定义绘制图标通过 `CustomPaint` 的语义包装暴露标签。

### 组件

- **按钮与命中区**：工具栏按钮与可点击图标使用 `LeafSpacing.target` 作为最小点击视觉尺寸，Android 实际最小命中尺寸参考 `BookGlassTokens.minimumHitExtent`；按下反馈使用 `LeafMotion.pressOpacity` 或停靠栏按压缩放令牌。
- **面板与弹层**：底部面板使用 `LeafRadius.sheet` 与 `RoundedSuperellipseBorder` 或 `ClipRSuperellipse`，表面色来自 `LeafColors.surface`；浮动面板/菜单使用 `LeafRadius.floating` / `LeafRadius.menu`；遮罩色使用 `LeafPrimitiveElevation` 中的面板/菜单/标注屏障令牌。面板可下拉关闭，背景滚动列表不被面板拖拽抢占。
- **玻璃材质**：优先使用 `ReaderGlassSurface`（阅读器选区/笔记/搜索浮层）与 `DockGlass`（停靠栏）。原生路径仅在 `bookNativeGlassAvailable` 为真且未开启高对比/降低透明度时启用；否则回退到实色表面与边框。前景交互控件、文本、键盘与命中层永远不受玻璃过滤影响；玻璃只作为背景材质。
- **阅读器浮动操作**：选区菜单与笔记编辑器使用 `_ReaderFloatingStyle` 的前景/破坏/链接/底色；编辑器提供取消/保存，明确保存才回传笔记。菜单布局与选区锚点保持间距并限制在安全区内。
- **书签与高亮**：书签使用统一的 `LeafBookmarkTokens` 几何与 `_bookmarkRibbonPath`，拉取预览以同一形状在填充与描边之间过渡；高亮绘制使用 `readerHighlightShape` 的上下纸色接缝与固定圆角，批注点位于行末右侧；`reading_render.dart` 绘制下划线，颜色由 `LeafReaderSemanticTokens.underlineFor` 按纸色选择。
- **统计与档案**：统计页面遵循编辑式骨架：背景/正文/次要/弱化文字/分割线来自页面组件令牌；阅读时长只映射到色阶或真实柱形，不虚构空桶。统计记录、图表与导出复用同一投影数据与令牌。
- **书架**：封面保持 2:3 比例与 `LeafShelfComponentTokens` 圆角/双层阴影；未知或缺失元数据保留占位封面，不从无关字段捏造书名/作者。收藏画布色使用语义浅色画布/深色表面。
- **停靠栏**：三个入口等宽排列，激活项使用语义激活色，空闲项在深色/浅色与高对比下有明确色值；停靠栏宽度、内边距、底部留白与高度使用 `LeafNavigationTokens`；标签页内容保持挂载，仅重建当前活动投影。

### 布局

- 使用 `LeafSpacing` 刻度表达间距，避免散落的近似值；间距与容器仅表达分组和层级。
- 页面内容尊重安全区与键盘遮挡；底部常驻控件为停靠栏预留空间，阅读器工具栏与页脚互斥并避开系统栏。
- 代表性宽度（包括 320、360、412 dp）与 2 倍字号下不得溢出或遮挡关键操作；窄屏时分段控件/选择器/筛选器应回退为纵向列表或可滚动区域。
- 文本与图标保持光学对齐：同一行数字使用等宽数字，标题与正文的字号/字重层级不得通过额外颜色堆叠来表达。

## 动效、手势与材质规范

- **时长与曲线**：标准时长、强调时长、菜单进入/退出、按压、导入反馈、墨色过渡与面板进入使用 `LeafPrimitiveMotion` / `LeafMotionTokens`；缓动优先 `easeOut`/`easeOutCubic`，菜单进入使用 `disclosureCurve`（平滑减速），退出使用对应反向曲线。
- **弹簧**：底部面板回弹、书签拉取与其他物理动效使用 `LeafPrimitiveMotion` 中的 `SpringDescription`；弹簧动效必须支持中断并保留位置/速度连续性。
- **按压反馈**：Cupertino 按钮使用按下透明度；停靠栏按压使用小幅缩放并支持 `reduceMotion` 直接取消动画；触感反馈仅在动画未被禁用时触发。
- **减少动态效果**：`MediaQuery.disableAnimationsOf(context)` 或 `BookGlassTokens.reduceMotionOf(context)` 为真时，所有非必要动效应跳过或使用 `Duration.zero`，不得阻止操作完成。需要保留状态反馈的动画应退化为瞬时状态变化。
- **降低透明度**：`BookGlassPreferences.reduceTransparency` 为真时停靠栏与阅读器玻璃回退到实色表面，不进行背景采样或折射；该偏好随应用外观设置传递到新路由与浮层。
- **手势**：阅读器支持点击显示/隐藏工具栏、翻页拖动、双指连续滚动、长按选择与拖拽把手、书签下拉预览、面板下拉关闭；手势不得破坏点击、键盘、文本选择或无障碍操作。系统返回与手势应遵循当前平台导航习惯。
- **材质参数**：原生液态玻璃参数集中在 `LeafGlassTokens`/`LeafPrimitiveMaterial`；兼容路径的光学参数（中心模糊、边缘宽度、折射、清漆、选区着色、面板涂层）同样只从令牌读取。不得在业务组件内新增散落的模糊/折射常量。
- **触觉反馈**：语义事件只通过 `LeafHapticTokens.semantics` 映射到上游 `haptic_feedback` 类型，Android 使用 `HapticsUsage.media` 以避免系统关闭触摸触感时 `USAGE_TOUCH` 被静音；设备不支持或上游调用失败时按 `LeafHapticTokens.fallbackPresets` 使用未修改的 `vibration` 预设回退；同一操作只调用一个上游库，按 `LeafHapticTokens.policies` 冷却禁止重复与叠加。触觉只在真实动作完成或阈值首次跨越时触发，不在动画帧、手势更新或重建中触发。设置面板「交互震动」复用「交互音效」的 `_bookPanel`、表面装饰、圆角列表与分隔线，不引入 Material 组件。

## 阅读器专项视觉约束

1. **纸张与墨色**：纸张仅从 `papers` 索引选择，默认浅色为白纸、深色为夜间纸；正文墨色由纸张亮度映射，白纸使用纯黑墨，深色纸使用暖浅墨，其余使用浅纸深墨。禁止在阅读正文上应用界面半透明表面或玻璃材质。
2. **排版完整性**：分页与渲染必须遵循 `Layout` 的段落测量、标题/副标题避孤行、章节强制分页、缩进与对齐；任何视觉调整不得改变文本偏移、分页几何、命中范围或锚点语义。
3. **高亮绘制仅影响外观**：高亮形状只做上下窄缝收缩与圆角裁切，不改变命中测试、选区把手、字形度量与分页；高亮颜色索引顺序是持久化数据，不得重排或复用。
4. **选区与批注**：选区使用纸张适配的蓝色把手与洗色；批注点固定在行末右侧并使用强调色；深色纸上高亮链接与下划线切换为对应亮色，保证对比度。
5. **书签几何**：书签可见墨迹右缘与正文右缘对齐，下拉预览只存在于手势进行中，不写入书签记录或页面纹理；保存后由翻页 painter 或连续滚动视图绘制同一丝带形状。
6. **翻页材质与降级**：卷页着色器 `shaders/turn.frag` 与停靠栏着色器 `shaders/dock.frag` 的曲率、阴影、阈值属于需实测验证的工程约束，不得凭视觉主观改参；着色器不可用、高对比、降低透明度或内存压力时显示完整静态页面或实色表面，不得出现空白页或伪文字。
7. **阅读器浮层**：选区菜单、笔记编辑器、搜索与目录以纸张/玻璃表面承载，但正文、选区与交互控件保持在过滤层之上；面板表面颜色与圆角使用令牌，键盘弹出时浮层避让且不遮挡关键操作。
8. **页面生命周期**：切换纸张、字号、边距或屏幕尺寸时按既有逻辑重新分页并淘汰旧布局/纹理；过渡期间旧纸色/新纸色与缓存资源按 `Reader` 生命周期释放，不残留无效图层。

## 组件复用与扩展规则

- **先查令牌再写数值**：新增 UI 先复用 `LeafColors`/`LeafSemanticTokens`、`LeafSpacing`、`LeafTypography` 与既有组件；确需新值时先判断是否已有维度令牌，不得复制近似色或近似间距。
- **共享与局部边界**：只有一个组件使用的绘制几何可保留为该组件的私有常量；至少两个组件复用或属于视觉系统语义时，提升到 `lib/design_tokens.dart` 并在此文档登记来源。
- **禁止重新定义既有视觉**：提取/重构必须从当前实现读取数值并保持视觉等价；不得借令牌化改变颜色、字号、间距、圆角、阴影、动效曲线或排版行为。
- **新增令牌要求**：具有明确复用价值、命名表达角色而非具体场景、属于已定义维度、与既有令牌不重复；同步更新本文源码索引与 `test/leaf_design_tokens_test.dart`。
- **不建立无意义抽象**：不为一次性局部数值建立多层令牌，不把私有绘制路径强行公开，不将设计令牌接入平台通道或运行时配置。
- **组件扩展**：新页面/浮层优先使用既有 `LeafIcon`、`ReaderGlassSurface`、`DockGlass`、`_bookPanel`、`LeafCalendarDaysIcon` 及共享文本/数字样式；需要新的变体时通过参数或令牌表达，不复制整段组件。

## 视觉回归验收标准

1. **静态分析与令牌测试**：`flutter analyze --no-pub` 无任何 error/warning/info；`flutter test --no-pub test/leaf_design_tokens_test.dart` 验证原始值、明暗语义映射、阅读纸张/墨色/高亮算法、`ThemeExtension` 与 `CupertinoThemeData` 桥接。
2. **业务回归**：按 [项目指引](../AGENTS.md) 选择检查，覆盖受影响的阅读器、统计或标签界面。
3. **代表性屏幕与主题**：UI 改动需在浅色、深色、至少 320 dp 窄屏与 2 倍字号下验证无溢出、无遮挡、关键操作可触达；修改阅读器渲染/翻页时同时验证分页、选区、高亮、书签与连续/卷页模式。
4. **可访问性状态**：验证高对比模式、减少动态效果与降低透明度下的回退行为；文本对比度与命中目标不低于既有标准。
5. **视觉等价**：纯令牌重构需验证现有测试画面/截图与改动前一致；确需视觉变更时属于独立任务，须单独评审并更新验收基线，不得在令牌化任务中顺便改观感。
6. **证据管理**：截图、日志与临时证据只写入被忽略的 `build/`；不提交临时截图或一次性审计文件。
