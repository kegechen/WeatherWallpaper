import QtQuick
import QtQuick.Controls
import QtQuick.Dialogs
import QtQuick.Layouts
import Qt5Compat.GraphicalEffects
import org.deepin.dtk 1.0 as D
import org.deepin.dtk.style 1.0 as DS
import "geo.js" as Geo

// 天气壁纸设置：读 /etc/wwp/weather.json 填进界面，"应用"时整份写回（配置里界面没有的字段原样保留）。
// 壁纸页面（host.js）每 2 秒看一次配置文件，写进去几秒内就生效，不用切换壁纸。字段含义见 deepin-v25/README.md。
// 界面和 Windows 版的卡片设置窗口（web/card.html）一个布局：两栏，左边基本信息、卡片内容、其他，
// 右边位置（预览图 + 六个位置按钮 + 偏移）、天气画面；每组设置一张卡片，分段按钮下面只显示选中那一项自己的设置。
// 窗口、按钮、输入框、开关都走 Qt Quick Controls 的标准控件，deepin 上 Chameleon 风格把它们映射成
// DTK QML 实现（主题、字体、圆角、活动色跟着系统走）；只有 DTK 没提供的分段容器用 D.ButtonBox，
// 图片圆角用 Rounded（Qt5Compat 的 OpacityMask，和控制中心的壁纸缩略图一样）。
D.ApplicationWindow {
    id: win

    title: "天气壁纸设置"
    width: 980
    height: 800
    minimumWidth: 680
    minimumHeight: 520
    // 窄于 860 时两栏改成上下排；内容最宽 1100、居中，再宽只是两边留白：不给最大化，横向也只留一点余量
    maximumWidth: 1200
    visible: true
    // DTK 窗口样式：圆角、阴影、DTK 标题栏（和控制中心等系统应用一致）。
    // 标题栏右上角的最小化 / 关闭按钮要看窗口 flags 里有没有对应的 Hint，不写就只剩一个菜单按钮。
    // 没有 WindowMaximizeButtonHint 时 DTK 标题栏不显示最大化按钮，双击标题栏也不会最大化
    D.DWindow.enabled: true
    flags: Qt.Window | Qt.WindowTitleHint | Qt.WindowCloseButtonHint | Qt.WindowMinimizeButtonHint
    header: D.TitleBar {
        icon.name: "wwp-settings"
        menu: Menu {
            D.ThemeMenu {}
            D.MenuSeparator {}
            D.QuitAction {}
        }
    }

    // ---- 和 host.js 一致的常量
    readonly property int cardW: 336
    readonly property string defaultShow: "hilo,src,aqi,feel,hum,wind,hours,days,sun,upd"
    // 卡片内容的键，顺序同 host.js / Windows 版 CardSpec.ShowKeys（配置里按这个顺序写）
    readonly property var showKeys: ["date", "week", "lunar", "hilo", "src", "aqi", "feel", "hum", "wind", "hours", "days", "sun", "upd"]
    // 勾选按组排，组名和文字同 Windows 版卡片设置
    readonly property var showGroups: [
        { t: "日期", items: [{ k: "date", t: "公历" }, { k: "week", t: "星期" }, { k: "lunar", t: "农历" }] },
        { t: "天气", items: [{ k: "hilo", t: "今天最高最低温" }, { k: "src", t: "定位方式" }] },
        { t: "指标", items: [{ k: "aqi", t: "空气" }, { k: "feel", t: "体感" }, { k: "hum", t: "湿度" }, { k: "wind", t: "风力" }] },
        { t: "预报", items: [{ k: "hours", t: "今天逐小时" }, { k: "days", t: "未来几天" }] },
        { t: "底部", items: [{ k: "sun", t: "日出日落" }, { k: "upd", t: "更新时间" }] }
    ]
    // 大 / 中 / 小只管这几项，日期、指标等其余勾选保持不变（同 Windows 版 SIZES）
    readonly property var sizes: [{ v: "l", t: "大卡片" }, { v: "m", t: "中卡片" }, { v: "s", t: "小卡片" }]
    readonly property var sizeKeys: ["hours", "days", "sun", "upd"]
    readonly property var sizeSets: ({ l: ["hours", "days", "sun", "upd"], m: ["hours", "sun", "upd"], s: [] })
    readonly property var positions: [
        { p: "tl", t: "左上" }, { p: "tc", t: "顶部居中" }, { p: "tr", t: "右上" },
        { p: "bl", t: "左下" }, { p: "bc", t: "底部居中" }, { p: "br", t: "右下" }
    ]
    readonly property var locModes: [
        { v: "auto", t: "自动定位" }, { v: "search", t: "搜索城市" }, { v: "coord", t: "输入经纬度" }
    ]
    readonly property var modes: [
        { v: "weather", t: "天气动画", d: "全屏画天空、云、雨雪和日月，跟着实时天气变化" },
        { v: "overlay", t: "壁纸叠加", d: "天气叠在选好的壁纸上：天空半透明，云、日月、雨雪照常" },
        { v: "minimal", t: "极简模式", d: "平时只显示壁纸和卡片，几乎不占 CPU；拿到第一份天气、转雨、下雪时整屏播一段动画" }
    ]
    readonly property var quoteModes: [
        { v: "off", t: "不显示" }, { v: "lock", t: "只在锁屏上" }, { v: "both", t: "桌面和锁屏" }
    ]
    readonly property var pageTabs: [
        { v: "card", t: "天气卡片" }, { v: "quote", t: "每日一句" }, { v: "scene", t: "高级设置" }
    ]
    readonly property var quoteColors: ["#ffffff", "#e6eef8", "#ffe8a3", "#b8ecff", "#c8d0dc", "#222831"]
    readonly property int defQuoteW: cardW * 3
    readonly property int quoteW: quoteBg ? cardW : Math.min(quoteWidth, Math.max(cardW, screenW - 32))
    readonly property int quoteH: quoteBg ? 96 : Math.max(36, Math.round(effectiveQuoteFontSize * 1.5 + 14))   // 预览图里每日一句的高度：随字号和背景估算
    readonly property int defFps: 24
    readonly property int defCloudFps: 6
    readonly property int maxCloudFps: 24
    readonly property real defSky: 0.45
    readonly property real defCloud: 0.72

    // ---- 配色
    readonly property color ink: palette.windowText
    readonly property color accent: palette.highlight
    readonly property bool dark: palette.window.hslLightness < 0.5
    // 分组背景、分隔线取控制中心（DccItemBackground）的色值
    readonly property color cardColor: dark ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(1, 1, 1, 1)
    readonly property color lineColor: dark ? Qt.rgba(1, 1, 1, 0.05) : Qt.rgba(0, 0, 0, 0.05)
    readonly property color errorColor: "#d23f31"
    readonly property real screenW: Screen.width > 0 ? Screen.width : 1440
    readonly property real screenH: Screen.height > 0 ? Screen.height : 960
    property bool ready: false         // 界面填好之后才开动画（不然一打开分段按钮的高亮块会从第一格滑过去）
    function fade(c, a) { return Qt.rgba(c.r, c.g, c.b, a) }

    // ---- 界面上的值：loadCfg 从配置读进来，buildCfg 拼回配置
    property var orig: ({})            // 读到的整份配置
    property string savedSig: ""       // 读进来时 buildCfg 的样子，用来判断改没改
    property string locMode: "auto"    // auto 按 IP 定位 / search 搜索城市 / coord 输入经纬度（配置里记在 locBy）
    property string cityName: ""       // 卡片上显示的名字：搜索时是选中的结果，输入经纬度时是显示名
    property string latText: ""
    property string lonText: ""
    property string autoName: ""       // 输入经纬度时自动填进显示名的名字：显示名还是它（没手改过）时，经纬度一改就换成新的反查结果
    property string revName: ""        // 按经纬度反查到的地名
    property string revMsg: ""
    property bool revBusy: false
    property int revSeq: 0             // 反查请求的序号：经纬度又改了，旧请求回来的结果就不要了
    property string mode: "weather"    // weather / overlay / minimal
    property string backdrop: ""       // 底层壁纸路径，"" = 没选（极简模式下 = 系统默认壁纸）
    property string lastBackdrop: ""   // 上一次用的底层壁纸：切回“天气动画”时配置里的 backdrop 会清空（host.js 靠它判断模式），路径记在这里，再切回叠加 / 极简不用重新选
    property string pendingImage: ""   // 刚从文件里选的图片：保存时由后台决定直接引用还是复制进系统目录
    property real skyOpacity: defSky
    property real cloudAlpha: defCloud
    property int playSeconds: 30
    property bool festive: true
    property bool panel: true
    property bool lockPanel: true      // 锁屏上也显示卡片
    property string cardPos: "tr"
    property int cardX: 32
    property int cardY: 32
    property string quoteMode: "off"   // 每日一句（配置里是 quote）：off 不显示 / lock 只在锁屏上 / both 桌面和锁屏
    property bool quoteBg: true        // 显示卡片背景和边框；false = 纯文字（宽度可调）
    property int quoteWidth: defQuoteW
    property int quoteFontSize: 0      // 0 = 默认（无卡片背景 20px / 有卡片背景 16px）；12–48 = 手动字号
    property string quoteColor: "#ffffff"
    property int quoteRefresh: 0       // 换一句触发序号（递增保存后通知壁纸立刻换一句）
    property string quotePos: "bc"
    property int quoteX: 0
    property int quoteY: 32
    property string activeTab: "card"  // 顶部页签：card 天气卡片 / quote 每日一句 / scene 天气画面（只是界面上的，不进配置）
    property var show: []
    property int refreshMin: 15
    property int fps: defFps
    property int cloudFps: defCloudFps

    property string status: ""
    property bool statusError: false
    property string ipState: ""        // "" 没查 / busy / ok / fail
    property string ipPlace: ""
    property string ipCoord: ""
    property bool searching: false
    property string searchQuery: ""    // 正在搜的词
    property var searchJob: null       // 正在搜的那一次（geo.js 的 search 返回的 { expire, cancel }）
    property string searchMsg: ""
    property var cityResults: []       // 城市搜索结果 { name, detail, lat, lon }（不用 ListModel：deepin 默认没装 QtQml.Models）
    property var wallState: ({ ok: false })
    property var systemWalls: []
    property var solidWalls: []
    property string wallTab: "image"
    property bool closeAfterSave: false
    property bool forceClose: false

    readonly property bool dirty: savedSig !== "" && JSON.stringify(buildCfg()) !== savedSig
    readonly property string problem: checkProblem()
    readonly property var modeInfo: modes.find(m => m.v === mode) || modes[0]
    // 当前页签正在调的卡片：在“每日一句”页签调每日一句，在“天气卡片”页签调天气卡片
    readonly property string tgt: activeTab === "quote" ? "quote" : "card"
    readonly property string curPos: tgt === "quote" ? quotePos : cardPos
    readonly property int curX: tgt === "quote" ? quoteX : cardX
    readonly property int curY: tgt === "quote" ? quoteY : cardY
    readonly property bool curShown: tgt === "quote" ? quoteMode !== "off" : panel
    readonly property int effectiveQuoteFontSize: quoteFontSize > 0 ? quoteFontSize : (quoteBg ? 16 : 20)
    readonly property color quotePreviewColor: /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(quoteColor.trim()) ? quoteColor.trim() : "#ffffff"
    // 现在的卡片内容是大 / 中 / 小哪一档，"" = 都不是（自定义）
    readonly property string cardSize: sizes.map(z => z.v).find(z => sizeKeys.every(k => (show.indexOf(k) >= 0) === (sizeSets[z].indexOf(k) >= 0))) || ""
    // 表单左边一列标签的宽度：两个字（城市、日期……）和四个字（刷新间隔……）各一种
    readonly property int labelW: Math.ceil(probe2.implicitWidth) + 4
    readonly property int labelW2: Math.ceil(probe4.implicitWidth) + 4
    readonly property int formIndent: labelW + 12
    // 预览里显示的底层壁纸：叠加没选时没有图；极简没选时是系统默认壁纸
    readonly property url backdropUrl: mode === "weather" || (mode === "overlay" && backdrop === "") ? ""
                                       : backend.fileUrl(backdrop !== "" ? backdrop : backend.defaultBackdrop)

    function yes(v) { return v === true || v === 1 || v === "true" }
    function num(v, d, lo, hi) {
        var n = Number(v)
        if (v === undefined || v === null || v === "" || !isFinite(n))
            return d
        return Math.min(hi, Math.max(lo, n))
    }
    function keyList(v) {
        var a = Array.isArray(v) ? v : typeof v === "string" ? v.split(",") : []
        return a.map(s => String(s).trim().toLowerCase()).filter(s => s !== "")
    }
    function setStatus(text, error) { status = text; statusError = !!error }
    function fileName(p) { return p.substring(p.lastIndexOf("/") + 1) }
    function pct(v) { return Math.round(v * 100) }
    function hasCoords() {
        var lt = latText.trim(), ln = lonText.trim()
        return lt !== "" && ln !== "" && isFinite(Number(lt)) && isFinite(Number(ln))
    }

    function loadCfg() {
        var c = backend.load()
        var err = backend.loadError()
        orig = c
        var hasLL = c.lat !== undefined && c.lat !== null && c.lat !== "" && c.lon !== undefined && c.lon !== null && c.lon !== ""
        cityName = typeof c.city === "string" ? c.city : ""
        latText = hasLL ? String(c.lat) : ""
        lonText = hasLL ? String(c.lon) : ""
        // 只有经纬度（或者上次就是输入经纬度）的按“输入经纬度”显示，有城市名的按“搜索城市”
        locMode = hasLL && (c.locBy === "coord" || cityName.trim() === "") ? "coord"
                : cityName.trim() !== "" || hasLL ? "search" : "auto"
        autoName = ""
        revName = ""
        revMsg = ""
        revBusy = false
        revSeq++
        backdrop = typeof c.backdrop === "string" ? c.backdrop.trim() : ""
        lastBackdrop = typeof c.lastBackdrop === "string" ? c.lastBackdrop.trim() : ""
        pendingImage = ""
        mode = yes(c.minimal) ? "minimal" : backdrop !== "" ? "overlay" : "weather"
        skyOpacity = num(c.skyOpacity, defSky, 0.05, 1)
        cloudAlpha = num(c.cloudAlpha, defCloud, 0.1, 1)
        playSeconds = Math.round(num(c.playSeconds, 30, 5, 3600))
        festive = c.festive !== false
        panel = c.panel !== false
        lockPanel = c.lockPanel !== false
        cardPos = /^[tb][lcr]$/.test(c.cardPos) ? c.cardPos : "tr"
        cardX = Math.round(num(c.cardX, 32, -4000, 4000))
        cardY = Math.round(num(c.cardY, 32, 0, 4000))
        quoteMode = c.quote === "lock" || c.quote === "both" ? c.quote : "off"
        quoteBg = c.quoteBg !== false
        quoteWidth = Math.round(num(c.quoteWidth, defQuoteW, cardW, 2400))
        quoteFontSize = c.quoteFontSize ? Math.round(num(c.quoteFontSize, 0, 12, 48)) : 0
        quoteColor = typeof c.quoteColor === "string" && /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(c.quoteColor.trim()) ? c.quoteColor.trim().toLowerCase() : "#ffffff"
        quoteRefresh = Math.round(num(c.quoteRefresh, 0, 0, 1e9))
        quotePos = /^[tb][lcr]$/.test(c.quotePos) ? c.quotePos : "bc"
        quoteX = Math.round(num(c.quoteX, quotePos[1] === "c" ? 0 : 32, -4000, 4000))
        quoteY = Math.round(num(c.quoteY, 32, 0, 4000))
        var want = keyList(Array.isArray(c.show) || typeof c.show === "string" ? c.show : defaultShow)
        var hide = keyList(c.hide)
        show = showKeys.filter(k => want.indexOf(k) >= 0 && hide.indexOf(k) < 0)
        refreshMin = Math.round(num(c.refresh, 15, 5, 180))
        fps = Math.round(num(c.fps, defFps, 5, 60))
        cloudFps = Math.round(num(c.cloudFps, defCloudFps, 1, maxCloudFps))
        stopSearch()
        cityResults = []
        searchMsg = ""
        savedSig = JSON.stringify(buildCfg())
        setStatus(err, err !== "")
        if (locMode === "auto")
            ipLocate()
    }

    function buildCfg() {
        var c = Object.assign({}, orig)
        if (locMode === "auto") {
            c.city = ""
            delete c.lat
            delete c.lon
            delete c.locBy
        } else {
            c.city = cityName.trim()
            if (hasCoords()) {
                c.lat = Number(latText)
                c.lon = Number(lonText)
            } else {
                delete c.lat
                delete c.lon
            }
            c.locBy = locMode   // 设置窗口自己记的：下次打开还显示成“搜索城市”还是“输入经纬度”。host.js 不读它
        }
        c.backdrop = mode === "weather" ? "" : backdrop
        c.minimal = mode === "minimal"
        // 上一次用的壁纸：backdrop 在天气动画模式下必须空（它是叠加的开关），路径存 lastBackdrop 供下次切回来用
        if (mode !== "weather" && backdrop !== "")
            c.lastBackdrop = backdrop
        c.playSeconds = playSeconds
        c.skyOpacity = Math.round(skyOpacity * 100) / 100
        c.cloudAlpha = Math.round(cloudAlpha * 100) / 100
        c.festive = festive
        c.panel = panel
        c.lockPanel = lockPanel
        c.cardPos = cardPos
        c.cardX = cardX
        c.cardY = cardY
        c.quote = quoteMode
        c.quoteBg = quoteBg
        c.quoteWidth = quoteWidth
        if (quoteFontSize >= 12 && quoteFontSize <= 48)
            c.quoteFontSize = quoteFontSize
        else
            delete c.quoteFontSize
        var qc = quoteColor.trim().toLowerCase()
        if (qc !== "" && qc !== "#ffffff" && /^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(qc))
            c.quoteColor = qc
        else
            delete c.quoteColor
        if (quoteRefresh > 0)
            c.quoteRefresh = quoteRefresh
        c.quotePos = quotePos
        c.quoteX = quoteX
        c.quoteY = quoteY
        c.show = show.join(",")
        delete c.hide          // 界面里勾的就是最终内容，写成完整的 show
        delete c.cardRight     // 旧版字段，换成了 cardPos / cardX / cardY
        delete c.cardTop
        c.refresh = refreshMin
        c.fps = fps
        c.cloudFps = cloudFps
        return c
    }

    function checkProblem() {
        if (locMode === "search") {
            if (cityName.trim() === "" && !hasCoords())
                return "搜索并点选一个城市，或者改回自动定位"
        } else if (locMode === "coord") {
            var lt = latText.trim(), ln = lonText.trim()
            if (lt === "" || ln === "")
                return "纬度和经度都要填"
            var a = Number(lt), b = Number(ln)
            if (!isFinite(a) || Math.abs(a) > 90)
                return "纬度要在 -90 到 90 之间"
            if (!isFinite(b) || Math.abs(b) > 180)
                return "经度要在 -180 到 180 之间"
        }
        if (mode === "overlay" && backdrop === "")
            return "壁纸叠加要先选一张底层壁纸"
        if (quoteMode !== "off" && quoteColor.trim() !== "" && !/^#([0-9a-f]{3}|[0-9a-f]{6})$/i.test(quoteColor.trim()))
            return "每日一句字体颜色请填 #rrggbb 格式（例如 #ffffff）"
        return ""
    }

    function nextQuote() {
        if (quoteMode === "off" || backend.busy)
            return
        if (problem !== "") {
            setStatus(problem, true)
            return
        }
        quoteRefresh = quoteRefresh + 1
        save()
    }

    function save() {
        if (problem !== "") {
            closeAfterSave = false   // 关窗时点了“保存”但设置有问题：窗口留着改，之后再保存成功也不自动关
            setStatus(problem, true)
            return
        }
        var img = mode !== "weather" && pendingImage !== "" && backdrop === pendingImage ? pendingImage : ""
        setStatus(img !== "" ? "正在处理图片并保存…" : "正在保存…", false)
        backend.save(buildCfg(), img)
    }

    function setLocMode(m) {
        if (m === locMode)
            return
        if (m === "coord")
            autoName = cityName   // 搜到的名字算自动的：接着改经纬度时，显示名跟着反查结果换
        revName = ""
        revMsg = ""
        revBusy = false
        revSeq++
        stopSearch()
        cityResults = []
        searchMsg = ""
        locMode = m
        if (m === "auto")
            ipLocate()
    }

    function setMode(m) {
        mode = m
        // 切回壁纸叠加 / 极简模式：接着用上次选过的底层壁纸
        if (m !== "weather" && backdrop === "" && lastBackdrop !== "")
            backdrop = lastBackdrop
    }

    function setShow(k, on) {
        var s = show.filter(x => x !== k)
        if (on)
            s.push(k)
        show = showKeys.filter(x => s.indexOf(x) >= 0)
    }
    // 大 / 中 / 小：只换逐小时、未来几天、底部一行，其余勾选不动
    function setSize(z) {
        var s = show.filter(k => sizeKeys.indexOf(k) < 0).concat(sizeSets[z])
        show = showKeys.filter(k => s.indexOf(k) >= 0)
    }

    // 卡片高度和位置：同 host.js 的 cardHeight / sendLayout（Windows 版 CardLayout.HeightOf）
    function cardHeight() {
        var has = k => show.indexOf(k) >= 0
        var h = 1 + 18 + 20
        if (has("date") || has("week") || has("lunar"))
            h += 3 + 17
        h += 6 + 76
        if (has("aqi") || has("feel") || has("hum") || has("wind"))
            h += 8 + 22
        if (has("hours"))
            h += 10 + 1 + 8 + 79
        if (has("days"))
            h += (has("hours") ? 4 : 10) + 1 + 8 + 142
        if (has("sun") || (has("upd") && has("src")))
            h += 12 + 15
        return h + 14 + 1
    }
    // 位置一栏正在调的卡片换到 pos 时的水平距离：居中时是离中线的偏移，靠边时是离边的距离，两种之间切换要重置
    function xFor(pos) { return (curPos[1] === "c") === (pos[1] === "c") ? curX : pos[1] === "c" ? 0 : 32 }
    // 卡片在屏幕上的位置（同 host.js）：pos 贴哪条边，ox / oy 离边多远，h 卡片高度，w 卡片宽度（默认 cardW）
    function rectAt(W, H, pos, ox, oy, h, w) {
        var cw = w > 0 ? w : cardW
        var g = num(orig.ground, 0.0444, 0, 0.3)
        var x = pos[1] === "l" ? ox : pos[1] === "r" ? W - cw - ox : (W - cw) / 2 + ox
        var y = pos[0] === "b" ? H * (1 - g) - oy - h : oy
        return Qt.rect(Math.max(0, Math.min(x, W - cw)), Math.max(0, Math.min(y, H - h)), cw, h)
    }
    // 每日一句的位置，算法同 host.js 的 quoteCard：和天气卡片叠在一起时顺着贴的那条边挪到它后面（间隔 12），那边放不下就放到另一边。
    // 只在锁屏上、锁屏上又不显示天气卡片时两张不会同时出现，不用让
    function quoteRect(W, H, pos, ox) {
        var r = rectAt(W, H, pos, ox, quoteY, quoteH, quoteW)
        if (!panel || (quoteMode === "lock" && !lockPanel))
            return r
        var a = rectAt(W, H, cardPos, cardX, cardY, cardHeight())
        if (!(r.x < a.x + a.width && a.x < r.x + r.width && r.y < a.y + a.height && a.y < r.y + r.height))
            return r
        var bottom = H * (1 - num(orig.ground, 0.0444, 0, 0.3))
        var below = a.y + a.height + 12, above = a.y - 12 - quoteH
        var canBelow = below + quoteH <= bottom, canAbove = above >= 0
        var y = pos[0] === "t" ? (canBelow || !canAbove ? below : above) : (canAbove || !canBelow ? above : below)
        return Qt.rect(r.x, Math.max(0, Math.min(y, H - quoteH)), r.width, quoteH)
    }
    // 正在调的卡片挪到 pos 时在哪（预览图里悬停的虚影）
    function targetRect(W, H, pos) {
        return tgt === "quote" ? quoteRect(W, H, pos, xFor(pos)) : rectAt(W, H, pos, xFor(pos), cardY, cardHeight())
    }
    function setPos(p) {
        var x = xFor(p)
        if (tgt === "quote") {
            quotePos = p
            quoteX = x
        } else {
            cardPos = p
            cardX = x
        }
    }
    function setOffX(v) { if (tgt === "quote") quoteX = v; else cardX = v }
    function setOffY(v) { if (tgt === "quote") quoteY = v; else cardY = v }
    function setQuoteMode(v) {
        if (v === quoteMode)
            return
        quoteMode = v
    }

    // 自动定位时看看 IP 定位到哪里（壁纸用的也是 ip-api.com）
    function ipLocate() {
        if (ipState === "busy" || ipState === "ok")
            return
        ipState = "busy"
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE)
                return
            try {
                var d = JSON.parse(x.responseText)
                if (d.status !== "success")
                    throw new Error(d.message || d.status)
                ipPlace = [d.city, d.regionName, d.country].filter((s, i, a) => s && a.indexOf(s) === i).join(" · ")
                ipCoord = d.lat.toFixed(2) + ", " + d.lon.toFixed(2)
                ipState = "ok"
            } catch (e) {
                ipPlace = "IP 定位失败（" + (x.status ? "HTTP " + x.status : "网络不通") + "）"
                ipState = "fail"
            }
        }
        x.open("GET", "http://ip-api.com/json/?lang=zh-CN")
        x.send()
    }

    // 城市搜索：Photon（OpenStreetMap）+ Open-Meteo（GeoNames）两个地名库一起查、合并排序，见 geo.js（同 Windows 版 WeatherService.SearchCity）。
    // 选中后连经纬度一起存，不会查歧义。搜着的时候改了词再搜：前一次作废（同 Windows 版卡片设置）
    function searchCity() {
        var q = cityField.text.trim()
        if (q === "" || (searching && q === searchQuery))
            return
        stopSearch()
        searching = true
        searchQuery = q
        searchMsg = ""
        cityResults = []
        var job = Geo.search(q, function (err, list) {
            if (job !== searchJob)
                return
            searchJob = null
            searchTimer.stop()
            searching = false
            if (err !== "") {
                searchMsg = "搜索失败：" + err
                return
            }
            cityResults = list
            if (list.length === 0)
                searchMsg = "没有找到“" + q + "”，换个写法试试：中文、拼音或英文都行，外国城市用英文名更容易搜到（如 Seoul）；还是没有就改用“输入经纬度”"
        })
        searchJob = job
        searchTimer.restart()
    }
    function stopSearch() {
        if (searchJob)
            searchJob.cancel()
        searchJob = null
        searchTimer.stop()
        searching = false
    }
    function pickCity(r) {
        cityName = r.name
        latText = r.lat.toFixed(4)
        lonText = r.lon.toFixed(4)
        cityResults = []
        searchMsg = ""
        cityField.text = ""   // 选好了清掉搜索词（同 Windows 版），选中的城市显示在下面一行
    }

    // 输入经纬度：停手 0.7 秒后按经纬度反查地名（BigDataCloud，壁纸按 IP 定位时反查用的也是它）。
    // 名字的拼法同 Windows 版 WeatherService.LookupName（geo.js 的 placeName：转成简体）
    function coordEdited() {
        revSeq++
        revBusy = false
        revName = ""
        revMsg = ""
        revTimer.restart()
    }
    function reverseLookup() {
        var la = Number(latText), lo = Number(lonText)
        if (locMode !== "coord" || !hasCoords() || Math.abs(la) > 90 || Math.abs(lo) > 180)
            return
        var seq = ++revSeq
        revBusy = true
        var x = new XMLHttpRequest()
        x.onreadystatechange = function () {
            if (x.readyState !== XMLHttpRequest.DONE || seq !== revSeq)
                return
            revBusy = false
            try {
                if (x.status !== 200)
                    throw new Error(x.status ? "HTTP " + x.status : "网络不通")
                var d = JSON.parse(x.responseText)
                var name = Geo.placeName(d) || Geo.zh.simplified(d.countryName || "")   // 海上等没有城市的地方：至少给个国家名
                if (name === "") {
                    revMsg = "这个位置反查不到地名，显示名可以自己填；不填的话卡片上显示经纬度"
                    return
                }
                revName = name
                if (cityName.trim() === "" || cityName === autoName) {
                    cityName = name
                    autoName = name
                }
            } catch (e) {
                revMsg = "反查地名失败（" + e.message + "），显示名可以自己填"
            }
        }
        x.open("GET", "https://api.bigdatacloud.net/data/reverse-geocode-client?latitude=" + la + "&longitude=" + lo + "&localityLanguage=zh")
        x.send()
    }
    // 纬度框里粘贴了“30.5928, 114.3055”这种（地图上复制的）：拆开分别填进纬度、经度
    function pasteCoords(t) {
        var m = /^\s*(-?\d+(?:\.\d+)?)\s*[,，\s]\s*(-?\d+(?:\.\d+)?)\s*$/.exec(t)
        if (!m)
            return false
        latText = ""          // 先清一下：值没变的话纬度框的绑定不会刷新，框里会留着整串
        latText = m[1]
        lonText = m[2]
        return true
    }

    function refreshWallState() { wallState = backend.wallpaperState() }

    Timer {
        id: revTimer
        interval: 700
        onTriggered: win.reverseLookup()
    }
    // 搜城市最多等 8 秒（QML 的 XMLHttpRequest 没有超时）：回来了一个库就用它的，都没回来按超时报错
    Timer {
        id: searchTimer
        interval: 8000
        onTriggered: if (win.searchJob) win.searchJob.expire()
    }

    Connections {
        target: backend
        function onSaved(ok, message, cfg) {
            if (!ok) {
                closeAfterSave = false
                setStatus("保存失败：" + message, true)
                return
            }
            if (closeAfterSave) {
                forceClose = true
                win.close()
                return
            }
            loadCfg()   // 按实际写进去的重新填（自选图片换成了 /var/lib/wwp 里的副本）
            refreshWallState()
            setStatus(wallState.ok && !(wallState.desktop && wallState.lockscreen)
                      ? "已保存。桌面或锁屏现在用的不是天气壁纸，点下面的“设为桌面和锁屏壁纸”才看得到"
                      : "已保存，壁纸几秒内就会更新", false)
        }
        function onWallpaperSet(ok, message) {
            refreshWallState()
            setStatus(ok ? "已把桌面和锁屏都设成天气壁纸" : "设置壁纸失败：" + message, !ok)
        }
    }

    onClosing: close => {
        if (dirty && !forceClose) {
            close.accepted = false
            confirmClose.show()
        }
    }

    Component.onCompleted: {
        systemWalls = backend.systemWallpapers()
        solidWalls = backend.solidWallpapers()
        loadCfg()
        refreshWallState()
        Qt.callLater(() => win.ready = true)
    }

    // 量表单标签的宽度用，不显示
    Label { id: probe2; visible: false; text: "城市" }
    Label { id: probe4; visible: false; text: "刷新间隔" }

    FileDialog {
        id: fileDialog
        title: "选择底层壁纸"
        nameFilters: ["图片 (*.jpg *.jpeg *.png *.webp *.bmp)", "所有文件 (*)"]
        onAccepted: {
            var p = backend.localPath(selectedFile)
            if (p !== "") {
                win.backdrop = p
                win.pendingImage = p
                wallDialog.close()
            }
        }
    }

    // 选底层壁纸：系统壁纸网格 + 从文件选择。
    // D.DialogWindow 是个独立的 Window（DTK 标题栏 + 窗口模糊背景），不是 Qt Quick Controls 的 Dialog：
    // 没有 open() / modal / contentItem，用 show() / modality，内容直接写成子项
    D.DialogWindow {
        id: wallDialog
        objectName: "wallDialog"
        title: "选择底层壁纸"
        icon: "wwp-settings"
        modality: Qt.WindowModal
        transientParent: win
        width: Math.min(760, Screen.desktopAvailableWidth - 80)
        height: Math.min(600, Screen.desktopAvailableHeight - 120)
        minimumWidth: width
        minimumHeight: height
        maximumWidth: width
        maximumHeight: height
        ColumnLayout {
            width: parent.width
            height: parent.height
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                visible: win.solidWalls.length > 0
                Segmented {
                    options: [
                        { v: "image", t: "图片壁纸 (" + win.systemWalls.length + ")" },
                        { v: "solid", t: "纯色壁纸 (" + win.solidWalls.length + ")" },
                    ]
                    current: win.wallTab
                    onPicked: v => win.wallTab = v
                }
                Item { Layout.fillWidth: true }
            }
            Hint {
                text: "系统自带 " + win.systemWalls.length + " 张图片壁纸"
                      + (win.solidWalls.length > 0 ? "、" + win.solidWalls.length + " 张纯色壁纸" : "")
                      + "，点一下就选中。从文件选的图片会复制一份到系统目录（/var/lib/wwp），原图挪走、删掉都不影响"
            }
            GridView {
                id: wallGrid
                readonly property int cols: Math.max(2, Math.floor(width / 180))
                Layout.fillWidth: true
                Layout.fillHeight: true
                cellWidth: Math.floor(width / cols)
                cellHeight: Math.round(cellWidth * 0.64)
                clip: true
                model: win.wallTab === "solid" ? win.solidWalls : win.systemWalls
                boundsBehavior: Flickable.StopAtBounds
                ScrollBar.vertical: ScrollBar {}
                delegate: Item {
                    id: cell
                    required property string modelData
                    readonly property bool sel: win.backdrop === modelData
                    width: wallGrid.cellWidth
                    height: wallGrid.cellHeight
                    Item {
                        anchors.fill: parent
                        anchors.margins: 10
                        Rounded {
                            anchors.fill: parent
                            radius: 8
                            Rectangle {
                                anchors.fill: parent
                                color: win.fade(win.ink, 0.08)
                            }
                            Image {
                                anchors.fill: parent
                                source: backend.fileUrl(cell.modelData)
                                sourceSize: Qt.size(320, 200)
                                fillMode: Image.PreserveAspectCrop
                                asynchronous: true
                                cache: true
                            }
                        }
                        Rectangle {
                            visible: cell.sel || cellMouse.containsMouse
                            anchors.fill: parent
                            anchors.margins: -5
                            radius: 13
                            color: "transparent"
                            border.width: cell.sel ? 3 : 2
                            border.color: cell.sel ? win.accent : win.fade(win.ink, 0.3)
                        }
                        Badge {
                            visible: cell.sel
                            anchors.right: parent.right
                            anchors.top: parent.top
                            anchors.margins: 6
                        }
                    }
                    MouseArea {
                        id: cellMouse
                        anchors.fill: parent
                        hoverEnabled: true
                        cursorShape: Qt.PointingHandCursor
                        onClicked: {
                            win.backdrop = cell.modelData
                            win.pendingImage = ""
                            wallDialog.close()
                        }
                    }
                }
            }
            RowLayout {
                Button {
                    text: "从文件选择…"
                    onClicked: fileDialog.open()
                }
                Item { Layout.fillWidth: true }
                Button {
                    text: "取消"
                    onClicked: wallDialog.close()
                }
            }
        }
    }

    // 关窗时还有没应用的修改：和 DTK 系统应用的确认框一样，标题 + 一句话 + 一排按钮
    D.DialogWindow {
        id: confirmClose
        objectName: "confirmClose"
        title: "有修改还没应用"
        icon: "wwp-settings"
        modality: Qt.WindowModal
        transientParent: win
        width: 440
        ColumnLayout {
            width: parent.width
            spacing: 20
            Label {
                Layout.fillWidth: true
                horizontalAlignment: Text.AlignHCenter
                wrapMode: Text.Wrap
                text: "关闭前要先应用这些修改吗？"
            }
            RowLayout {
                Layout.fillWidth: true
                Layout.bottomMargin: 10
                spacing: 10
                Button {
                    Layout.fillWidth: true
                    text: "取消"
                    onClicked: confirmClose.close()
                }
                Button {
                    Layout.fillWidth: true
                    text: "放弃修改"
                    onClicked: {
                        win.forceClose = true
                        confirmClose.close()
                        win.close()
                    }
                }
                D.RecommandButton {
                    Layout.fillWidth: true
                    text: "保存并关闭"
                    enabled: !backend.busy
                    onClicked: {
                        win.closeAfterSave = true
                        win.save()
                    }
                }
            }
        }
    }

    // -------------------------------------------------------------------------------------------------------------- 小组件

    // 一组设置：圆角卡片，标题写在卡片里（同 Windows 卡片设置窗口的 section + h2），标题右边可以放一个小字（trailing）
    component Section: Rectangle {
        id: sec
        property string title
        property alias trailing: tail.data
        default property alias body: inner.data
        readonly property int pad: 16
        Layout.fillWidth: true
        implicitHeight: col.implicitHeight + pad * 2
        radius: DS.Style.control.radius
        color: win.cardColor
        ColumnLayout {
            id: col
            x: sec.pad
            y: sec.pad
            width: sec.width - sec.pad * 2
            spacing: 12
            RowLayout {
                Layout.fillWidth: true
                spacing: 10
                Label {
                    Layout.fillWidth: true
                    text: sec.title
                    font.family: D.DTK.fontManager.t6.family
                    font.pixelSize: D.DTK.fontManager.t6.pixelSize
                    font.weight: Font.DemiBold
                }
                RowLayout {
                    id: tail
                    spacing: 8
                }
            }
            ColumnLayout {
                id: inner
                Layout.fillWidth: true
                spacing: 12
            }
        }
    }
    component Divider: Rectangle {
        Layout.fillWidth: true
        implicitHeight: 1
        color: win.lineColor
    }
    component Hint: Label {
        Layout.fillWidth: true
        wrapMode: Text.Wrap
        opacity: 0.6
        font: D.DTK.fontManager.t9
    }
    // 表单左边一列的标签（同 Windows 版 .form 的 label：淡一点、定宽，控件对齐成一列）
    component FormLabel: Label {
        property int w: win.labelW
        Layout.preferredWidth: w
        Layout.minimumWidth: w
        opacity: 0.7
    }
    // 帧率滑块：整数，右边显示当前值
    component FpsSlider: RowLayout {
        id: fs
        property alias from: sl.from
        property alias to: sl.to
        property int fps
        signal picked(int v)
        Layout.fillWidth: true
        spacing: 8
        Slider {
            id: sl
            Layout.fillWidth: true
            // DTK 的滑块把手柄贴着上边画，整块的高度却按手柄的 implicitHeight（比画出来的高）算，和同一行的文字对不齐：
            // 高度就定成手柄画出来的高度
            implicitHeight: handle ? handle.height : 24
            stepSize: 1
            snapMode: Slider.SnapAlways
            highlightedPassedGroove: true
            value: fs.fps
            onMoved: fs.picked(Math.round(value))
        }
        Label {
            text: fs.fps + " fps"
            Layout.preferredWidth: 52
            horizontalAlignment: Text.AlignRight
        }
    }
    // 勾选框 + 下面一行说明（同 Windows 版的 label.chk）
    component CheckRow: ColumnLayout {
        id: cr
        property alias text: cb.text
        property alias checked: cb.checked
        property string desc
        signal toggled(bool on)
        Layout.fillWidth: true
        spacing: 0
        CheckBox {
            id: cb
            Layout.fillWidth: true
            onToggled: cr.toggled(checked)
        }
        Hint {
            visible: cr.desc !== ""
            Layout.leftMargin: cb.leftPadding + (cb.indicator ? cb.indicator.width : 20) + cb.spacing
            text: cr.desc
        }
    }
    // 分段按钮：DTK 的 ButtonBox —— 几个可勾选的 ToolButton 连成一排，由 DTK 画选中背板（带滑动动画）。
    // ButtonBox 的 default property 是 buttons，按钮必须直接写成它的子项（不能运行时再创建），
    // 所以这里固定摆 3 个，options 不够 3 项时多的隐藏（目前用到的分段都是 3 项）。
    // current 不是任何一项时（卡片内容不是大 / 中 / 小里的哪一档）一个都不亮
    component Segmented: D.ButtonBox {
        id: seg
        property var options: []       // [{ v: 值, t: 文字 }]，最多 3 项
        property var current
        signal picked(var v)
        Layout.fillWidth: true
        SegButton { box: seg; idx: 0 }
        SegButton { box: seg; idx: 1 }
        SegButton { box: seg; idx: 2 }
    }
    component SegButton: D.ToolButton {
        id: sb
        property var box
        property int idx
        readonly property var opt: box.options[idx]
        visible: opt !== undefined
        text: opt ? opt.t : ""
        checkable: true
        checked: opt !== undefined && opt.v === box.current
        Layout.fillWidth: true
        Layout.minimumWidth: 80
        Layout.preferredWidth: 100     // 几个按钮一样宽，平分整行
        onClicked: box.picked(opt.v)
    }
    // 六个位置按钮上的小图标：一块屏，卡片在哪个角（同 Windows 版 .grid i）
    component PosIcon: Rectangle {
        id: pi
        property string pos
        property color tint
        implicitWidth: 22
        implicitHeight: 15
        radius: 2
        color: "transparent"
        border.width: 1
        border.color: win.fade(tint, 0.55)
        Rectangle {
            width: 7
            height: 5
            radius: 1
            color: pi.tint
            x: pi.pos[1] === "l" ? 2 : pi.pos[1] === "r" ? pi.width - width - 2 : (pi.width - width) / 2
            y: pi.pos[0] === "t" ? 2 : pi.height - height - 2
        }
    }
    component PosButton: Button {
        id: pb
        property string pos
        property string label
        readonly property bool sel: win.curPos === pos
        Layout.fillWidth: true
        Layout.preferredWidth: 100     // 三列一样宽
        highlighted: sel
        onClicked: win.setPos(pos)
        contentItem: Item {
            implicitWidth: pbRow.implicitWidth
            implicitHeight: pbRow.implicitHeight
            Row {
                id: pbRow
                anchors.centerIn: parent
                spacing: 7
                PosIcon {
                    anchors.verticalCenter: parent.verticalCenter
                    pos: pb.pos
                    tint: pbText.color
                }
                Label {
                    id: pbText
                    anchors.verticalCenter: parent.verticalCenter
                    text: pb.label
                    color: pb.sel ? win.palette.highlightedText : win.ink
                }
            }
        }
    }
    // 选中标记：活动色圆点里一个勾
    component Badge: Rectangle {
        implicitWidth: 22
        implicitHeight: 22
        radius: width / 2
        color: win.accent
        Label {
            anchors.centerIn: parent
            text: "✓"
            font.family: D.DTK.fontManager.t8.family
            font.pixelSize: D.DTK.fontManager.t8.pixelSize
            font.bold: true
            color: win.palette.highlightedText
        }
    }
    // 圆角裁剪：里面的子项（图片、天空、云……）整体按 radius 裁成圆角，鼠标事件照常。
    // 和控制中心壁纸缩略图一样用 OpacityMask（Chameleon 风格本来就依赖 qt5compat-graphicaleffects）
    component Rounded: Item {
        id: rd
        property real radius: 8
        clip: true
        layer.enabled: Qt.platform.pluginName !== "offscreen"
        layer.effect: OpacityMask {
            maskSource: maskRect
        }
        Rectangle {
            id: maskRect
            visible: false
            width: rd.width
            height: rd.height
            radius: rd.radius
        }
    }
    // 预览里的一朵云（几个圆叠起来，整体按不透明度画：layer 让重叠的地方不会更白）
    component Cloud: Item {
        width: 90
        height: 46
        layer.enabled: true
        Rectangle { x: 0; y: 20; width: 90; height: 26; radius: 13; color: "#f6f8fb" }
        Rectangle { x: 13; y: 7; width: 34; height: 34; radius: 17; color: "#f6f8fb" }
        Rectangle { x: 35; y: 0; width: 40; height: 40; radius: 20; color: "#f6f8fb" }
        Rectangle { x: 60; y: 13; width: 26; height: 26; radius: 13; color: "#f6f8fb" }
    }
    // 预览用的白天天空
    component SkyGradient: Rectangle {
        anchors.fill: parent
        gradient: Gradient {
            GradientStop { position: 0; color: "#3f7fcf" }
            GradientStop { position: 1; color: "#a8cff2" }
        }
    }

    // 屏幕预览图：在“天气卡片”、“每日一句”、“天气画面”三个页签共用。
    // interactive = true 时可点击六宫格挪位置、悬停画虚影、点击另一张淡色卡片切换页签
    component ScreenPreview: Rounded {
        id: sp
        property bool interactive: true
        property real thumbW: 388
        radius: 8
        readonly property real k: width / win.screenW
        readonly property rect card: win.rectAt(win.screenW, win.screenH, win.cardPos, win.cardX, win.cardY, win.cardHeight())
        readonly property rect quote: win.quoteRect(win.screenW, win.screenH, win.quotePos, win.quoteX)
        property string hoverPos: ""
        property bool overOther: false
        readonly property rect ghost: interactive && hoverPos !== "" ? win.targetRect(win.screenW, win.screenH, hoverPos) : Qt.rect(0, 0, 0, 0)
        Layout.alignment: Qt.AlignHCenter
        Layout.preferredWidth: thumbW
        Layout.preferredHeight: Math.round(thumbW * win.screenH / win.screenW)

        SkyGradient {}
        Image {
            anchors.fill: parent
            visible: win.mode !== "weather"
            source: win.backdropUrl
            sourceSize.width: 880
            fillMode: Image.PreserveAspectCrop
            asynchronous: true
        }
        SkyGradient {
            visible: win.mode === "overlay"
            opacity: win.skyOpacity
        }
        Rectangle {
            visible: win.mode !== "minimal"
            x: parent.width * 0.1
            y: parent.height * 0.1
            width: parent.width * 0.085
            height: width
            radius: width / 2
            color: "#ffe68a"
            opacity: 0.9
        }
        Cloud {
            visible: win.mode !== "minimal"
            x: parent.width * 0.24
            y: parent.height * 0.17
            opacity: win.mode === "overlay" ? win.cloudAlpha : 0.85
        }
        Rectangle {
            anchors.left: parent.left
            anchors.right: parent.right
            anchors.bottom: parent.bottom
            height: Math.max(4, Math.round(parent.height * win.num(win.orig.ground, 0.0444, 0, 0.3)))
            color: "#55000000"
        }
        Rectangle {   // 悬停虚影
            visible: sp.interactive && win.curShown && sp.hoverPos !== "" && !sp.overOther && sp.hoverPos !== win.curPos
            x: sp.ghost.x * sp.k
            y: sp.ghost.y * sp.k
            width: sp.ghost.width * sp.k
            height: sp.ghost.height * sp.k
            radius: (win.tgt === "quote" && !win.quoteBg) ? 4 : 14 * sp.k
            color: "#33ffffff"
            border.color: "#b3ffffff"
        }
        Rectangle {   // 天气卡片
            visible: win.panel || !sp.interactive
            x: sp.card.x * sp.k
            y: sp.card.y * sp.k
            width: sp.card.width * sp.k
            height: sp.card.height * sp.k
            radius: 14 * sp.k
            color: "#66ffffff"
            border.color: "#e6ffffff"
            opacity: !win.panel ? 0.25 : (!sp.interactive || win.tgt === "card") ? 1 : 0.45
            Behavior on x { enabled: win.ready; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: win.ready; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on height { enabled: win.ready; NumberAnimation { duration: 150 } }
        }
        Rectangle {   // 每日一句：按当前背景、宽度、文字颜色实时预览
            visible: win.quoteMode !== "off"
            x: sp.quote.x * sp.k
            y: sp.quote.y * sp.k
            width: sp.quote.width * sp.k
            height: sp.quote.height * sp.k
            radius: win.quoteBg ? 14 * sp.k : 4
            color: win.quoteBg ? "#66ffffff" : "transparent"
            border.color: win.quoteBg ? "#e6ffffff" : ((!sp.interactive || win.tgt === "quote") ? "#99ffffff" : "#44ffffff")
            opacity: (!sp.interactive || win.tgt === "quote") ? 1 : 0.45
            Behavior on x { enabled: win.ready; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on y { enabled: win.ready; NumberAnimation { duration: 200; easing.type: Easing.OutCubic } }
            Behavior on width { enabled: win.ready; NumberAnimation { duration: 150 } }
            Behavior on height { enabled: win.ready; NumberAnimation { duration: 150 } }
            Column {
                anchors.centerIn: parent
                spacing: Math.max(2, parent.height * 0.14)
                Repeater {
                    model: win.quoteBg ? [0.78, 0.5] : [0.72]
                    delegate: Rectangle {
                        required property real modelData
                        width: sp.quote.width * sp.k * modelData
                        height: Math.max(1.5, sp.quote.height * sp.k * (win.quoteBg ? 0.1 : 0.24))
                        radius: height / 2
                        color: win.quotePreviewColor
                        opacity: win.quoteBg ? 0.85 : 0.95
                    }
                }
            }
        }
        Repeater {   // 六个点击区：三列两行
            model: sp.interactive ? win.positions : []
            delegate: MouseArea {
                required property var modelData
                x: "lcr".indexOf(modelData.p[1]) * sp.width / 3
                y: modelData.p[0] === "t" ? 0 : sp.height / 2
                width: sp.width / 3
                height: sp.height / 2
                enabled: win.curShown
                hoverEnabled: true
                cursorShape: Qt.PointingHandCursor
                onContainsMouseChanged: {
                    if (containsMouse)
                        sp.hoverPos = modelData.p
                    else if (sp.hoverPos === modelData.p)
                        sp.hoverPos = ""
                }
                onClicked: win.setPos(modelData.p)
            }
        }
        MouseArea {   // 点另一张淡色卡片：直接跳到它的设置页签
            readonly property rect r: win.tgt === "quote" ? sp.card : sp.quote
            visible: sp.interactive && win.quoteMode !== "off" && win.panel
            x: r.x * sp.k
            y: r.y * sp.k
            width: r.width * sp.k
            height: r.height * sp.k
            hoverEnabled: true
            cursorShape: Qt.PointingHandCursor
            onContainsMouseChanged: sp.overOther = containsMouse
            onVisibleChanged: if (!visible) sp.overOther = false
            onClicked: win.activeTab = win.tgt === "quote" ? "card" : "quote"
        }
    }

    // 位置设置面板（天气卡片和每日一句页签共用）
    component PosPanel: Section {
        id: pp
        property real thumbW: 388
        title: "位置"
        ScreenPreview {
            interactive: true
            thumbW: pp.thumbW
        }
        ColumnLayout {
            Layout.fillWidth: true
            enabled: win.curShown
            opacity: win.curShown ? 1 : 0.45
            spacing: 12
            GridLayout {
                Layout.fillWidth: true
                columns: 3
                columnSpacing: 6
                rowSpacing: 6
                Repeater {
                    model: win.positions
                    delegate: PosButton {
                        required property var modelData
                        pos: modelData.p
                        label: modelData.t
                    }
                }
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 12
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 100
                    spacing: 4
                    Label {
                        text: (win.curPos[1] === "l" ? "离左边" : win.curPos[1] === "r" ? "离右边" : "离中线（正数往右）") + " · 像素"
                        opacity: 0.7
                        font: D.DTK.fontManager.t9
                    }
                    SpinBox {
                        Layout.fillWidth: true
                        from: win.curPos[1] === "c" ? -2000 : 0; to: 2000; stepSize: 4
                        editable: true
                        value: win.curX
                        onValueModified: win.setOffX(value)
                    }
                }
                ColumnLayout {
                    Layout.fillWidth: true
                    Layout.preferredWidth: 100
                    spacing: 4
                    Label {
                        text: (win.curPos[0] === "b" ? "离下边（任务栏上方）" : "离上边") + " · 像素"
                        opacity: 0.7
                        font: D.DTK.fontManager.t9
                    }
                    SpinBox {
                        Layout.fillWidth: true
                        from: 0; to: 2000; stepSize: 4
                        editable: true
                        value: win.curY
                        onValueModified: win.setOffY(value)
                    }
                }
            }
            Hint {
                text: "点预览图里的六块区域或上面的按钮换位置。"
                      + (win.tgt === "quote" && win.panel ? "和天气卡片碰上时排到它后面。" : "")
                      + (win.quoteMode !== "off" && win.panel ? "点预览图里淡的那张卡片可直接切过去设置。" : "")
                      + (win.tgt === "quote" || win.lockPanel ? "锁屏上位置和大小与桌面一样。" : "")
            }
        }
    }

    // -------------------------------------------------------------------------------------------------------------- 内容

    // 参考 Windows 版的卡片设置窗口（web/card.html）：顶部固定页签按对象分组（天气卡片 / 每日一句 / 天气画面），
    // 每个页签内部两栏布局（窄窗口自动上下排），同一张卡片的开关、外观、位置都在同一页完成，不再左右割裂
    ColumnLayout {
        anchors.fill: parent
        spacing: 0

        // 顶部固定页签栏
        Item {
            Layout.fillWidth: true
            implicitHeight: 44
            RowLayout {
                anchors.fill: parent
                anchors.leftMargin: 24
                anchors.rightMargin: 24
                spacing: 4
                Repeater {
                    model: win.pageTabs
                    delegate: Item {
                        id: tabItem
                        required property var modelData
                        readonly property bool on: win.activeTab === modelData.v
                        readonly property bool dimmed: (modelData.v === "card" && !win.panel)
                                                       || (modelData.v === "quote" && win.quoteMode === "off")
                        implicitWidth: tabLabel.implicitWidth + 32
                        Layout.fillHeight: true
                        Rectangle {
                            anchors.fill: parent
                            anchors.topMargin: 4
                            anchors.bottomMargin: 2
                            radius: 6
                            color: tabItem.on ? win.fade(win.ink, 0.06)
                                 : tabMouse.containsMouse ? win.fade(win.ink, 0.04) : "transparent"
                        }
                        Row {
                            id: tabLabel
                            anchors.centerIn: parent
                            spacing: 6
                            Rectangle {
                                visible: tabItem.modelData.v !== "scene"
                                anchors.verticalCenter: parent.verticalCenter
                                width: 6
                                height: 6
                                radius: 3
                                color: tabItem.dimmed ? win.fade(win.ink, 0.28) : "#2bb673"
                            }
                            Label {
                                text: tabItem.modelData.t
                                font.weight: tabItem.on ? Font.DemiBold : Font.Normal
                                opacity: tabItem.on ? 1 : (tabItem.dimmed ? 0.45 : 0.72)
                            }
                        }
                        Rectangle {
                            visible: tabItem.on
                            anchors.left: parent.left
                            anchors.right: parent.right
                            anchors.leftMargin: 12
                            anchors.rightMargin: 12
                            anchors.bottom: parent.bottom
                            height: 3
                            radius: 1.5
                            color: win.accent
                        }
                        MouseArea {
                            id: tabMouse
                            anchors.fill: parent
                            hoverEnabled: true
                            cursorShape: Qt.PointingHandCursor
                            onClicked: {
                                win.activeTab = tabItem.modelData.v
                                sv.contentItem.contentY = 0
                            }
                        }
                    }
                }
                Item { Layout.fillWidth: true }
                Label {
                    visible: win.activeTab === "card" && !win.panel
                    text: "天气卡片已隐藏"
                    opacity: 0.55
                    font: D.DTK.fontManager.t9
                }
                Label {
                    visible: win.activeTab === "quote" && win.quoteMode === "off"
                    text: "每日一句未开启"
                    opacity: 0.55
                    font: D.DTK.fontManager.t9
                }
            }
            Rectangle {
                anchors.left: parent.left
                anchors.right: parent.right
                anchors.bottom: parent.bottom
                height: 1
                color: win.lineColor
            }
        }

        ScrollView {
            id: sv
            Layout.fillWidth: true
            Layout.fillHeight: true
            contentWidth: availableWidth
            contentHeight: pageWrap.implicitHeight + 28
            clip: true

            ColumnLayout {
                id: pageWrap
                readonly property bool wide: sv.availableWidth >= 860
                readonly property real rightW: wide ? 420 : width
                readonly property real thumbW: Math.min(rightW - 32, 440)
                width: Math.min(sv.availableWidth - 40, 1100)
                x: (sv.availableWidth - width) / 2
                y: 12
                spacing: 12

                // ================ 页签 1：天气卡片 ================
                GridLayout {
                    visible: win.activeTab === "card"
                    Layout.fillWidth: true
                    columns: pageWrap.wide ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 12
                Section {
                    title: "基本信息"
                    RowLayout {
                        Layout.fillWidth: true
                        spacing: 12
                        FormLabel { text: "城市" }
                        Segmented {
                            options: win.locModes
                            current: win.locMode
                            onPicked: v => win.setLocMode(v)
                        }
                    }

                    // 搜索城市：搜索框 + 结果列表（经纬度跟着选中的结果走，这里不能改）
                    ColumnLayout {
                        visible: win.locMode === "search"
                        Layout.fillWidth: true
                        Layout.leftMargin: win.formIndent
                        spacing: 8
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            TextField {
                                id: cityField
                                Layout.fillWidth: true
                                placeholderText: "城市、区县或景区，如 武汉、婺源、神农架"
                                onAccepted: win.searchCity()
                            }
                            Button {
                                readonly property string q: cityField.text.trim()
                                text: win.searching && q === win.searchQuery ? "搜索中…" : "搜索"
                                enabled: q !== "" && !(win.searching && q === win.searchQuery)   // 搜着的时候改了词还能再搜
                                onClicked: win.searchCity()
                            }
                        }
                        Hint {
                            visible: text !== ""
                            text: win.searchMsg
                        }
                        Rectangle {
                            visible: win.cityResults.length > 0
                            Layout.fillWidth: true
                            implicitHeight: results.implicitHeight + 8
                            radius: 10
                            color: "transparent"
                            border.color: win.lineColor
                            ColumnLayout {
                                id: results
                                x: 4
                                y: 4
                                width: parent.width - 8
                                spacing: 0
                                Repeater {
                                    model: win.cityResults
                                    delegate: ItemDelegate {
                                        id: res
                                        required property var modelData
                                        Layout.fillWidth: true
                                        contentItem: RowLayout {
                                            spacing: 10
                                            Label {
                                                text: res.modelData.name
                                                font.weight: Font.DemiBold
                                            }
                                            Label {
                                                Layout.fillWidth: true
                                                text: res.modelData.detail
                                                elide: Text.ElideRight
                                                opacity: 0.6
                                            }
                                            Label {
                                                text: res.modelData.lat.toFixed(2) + ", " + res.modelData.lon.toFixed(2)
                                                opacity: 0.45
                                                font: D.DTK.fontManager.t9
                                            }
                                        }
                                        onClicked: win.pickCity(res.modelData)
                                    }
                                }
                                // OpenStreetMap 的数据要求署名（同 Windows 版搜索结果的最后一行）
                                Label {
                                    Layout.fillWidth: true
                                    Layout.leftMargin: 12
                                    Layout.topMargin: 2
                                    Layout.bottomMargin: 4
                                    text: "地名数据：© OpenStreetMap 贡献者、GeoNames"
                                    opacity: 0.45
                                    font: D.DTK.fontManager.t9
                                }
                            }
                        }
                    }

                    // 输入经纬度：纬度、经度一行（同 Windows 版），下面是名称（按经纬度自动反查，可以改）
                    RowLayout {
                        visible: win.locMode === "coord"
                        Layout.fillWidth: true
                        Layout.leftMargin: win.formIndent
                        spacing: 8
                        Label { text: "纬度"; opacity: 0.7 }
                        TextField {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 100
                            placeholderText: "如 30.5928，南纬为负"
                            text: win.latText
                            onTextEdited: {
                                if (!win.pasteCoords(text))
                                    win.latText = text
                                win.coordEdited()
                            }
                        }
                        Label { text: "经度"; opacity: 0.7; Layout.leftMargin: 4 }
                        TextField {
                            Layout.fillWidth: true
                            Layout.preferredWidth: 100
                            placeholderText: "如 114.3055，西经为负"
                            text: win.lonText
                            onTextEdited: {
                                win.lonText = text
                                win.coordEdited()
                            }
                        }
                    }
                    RowLayout {
                        visible: win.locMode === "coord"
                        Layout.fillWidth: true
                        spacing: 12
                        FormLabel { text: "名称" }
                        TextField {
                            Layout.fillWidth: true
                            placeholderText: "卡片上显示的名字，留空显示经纬度"
                            text: win.cityName
                            onTextEdited: win.cityName = text
                        }
                    }

                    // 现在定位到哪里（同 Windows 版城市下面那一行）
                    ColumnLayout {
                        visible: win.locMode === "auto"
                        Layout.fillWidth: true
                        Layout.leftMargin: win.formIndent
                        spacing: 4
                        RowLayout {
                            Layout.fillWidth: true
                            spacing: 8
                            Rectangle {
                                implicitWidth: 8
                                implicitHeight: 8
                                radius: 4
                                color: win.ipState === "ok" ? "#2bb673" : win.ipState === "fail" ? win.errorColor : win.fade(win.ink, 0.3)
                            }
                            Label {
                                Layout.fillWidth: win.ipState !== "ok"
                                elide: Text.ElideRight
                                text: win.ipState === "ok" || win.ipState === "fail" ? win.ipPlace : "正在按 IP 定位…"
                                font.weight: win.ipState === "ok" ? Font.DemiBold : Font.Normal
                            }
                            Label {
                                visible: win.ipState === "ok"
                                Layout.fillWidth: true
                                text: win.ipCoord
                                opacity: 0.55
                            }
                        }
                        Hint {
                            text: win.ipState === "fail" ? "壁纸会自己过一会儿重试；一直失败的话改用“搜索城市”或“输入经纬度”"
                                                         : "按 IP 定位，换了地方会跟着变；走代理、VPN 时可能不准，不准就改用“搜索城市”或“输入经纬度”"
                        }
                    }
                    RowLayout {
                        visible: win.locMode === "search" && (win.cityName.trim() !== "" || win.hasCoords())
                        Layout.fillWidth: true
                        Layout.leftMargin: win.formIndent
                        spacing: 8
                        Badge {
                            implicitWidth: 18
                            implicitHeight: 18
                        }
                        Label {
                            text: win.cityName.trim() !== "" ? win.cityName : "（没有名字）"
                            font.weight: Font.DemiBold
                        }
                        Label {
                            Layout.fillWidth: true
                            elide: Text.ElideRight
                            opacity: 0.55
                            text: win.hasCoords() ? Number(win.latText).toFixed(4) + ", " + Number(win.lonText).toFixed(4)
                                                  : "没定经纬度：壁纸会查地名库里第一个同名的地方，最好搜一下点选"
                        }
                    }
                    RowLayout {
                        visible: win.locMode === "coord"
                        Layout.fillWidth: true
                        Layout.leftMargin: win.formIndent
                        spacing: 8
                        Hint {
                            text: win.revBusy ? "正在按经纬度反查地名…"
                                  : win.revMsg !== "" ? win.revMsg
                                  : "改了经纬度，名称会自动换成反查到的地名（自己改过的不动）。可以把地图上复制的“30.5928, 114.3055”直接粘贴进纬度框"
                        }
                        Button {
                            visible: !win.revBusy && win.revName !== "" && win.revName !== win.cityName
                            flat: true
                            text: "改用“" + win.revName + "”"
                            onClicked: {
                                win.cityName = win.revName
                                win.autoName = win.revName
                            }
                        }
                    }
                }

                // 卡片内容：上面大 / 中 / 小三个快捷档（只管逐小时、未来几天、底部一行），下面按组逐项勾选；
                // 勾选正好是某一档时那档亮起，标题右边是卡片大小（同 Windows 版）
                Section {
                    title: "卡片内容"
                    trailing: Label {
                        text: (win.cardSize === "" ? "自定义 · " : "") + win.cardW + " × " + win.cardHeight()
                        opacity: 0.6
                        font: D.DTK.fontManager.t9
                    }
                    ColumnLayout {
                        Layout.fillWidth: true
                        enabled: win.panel
                        opacity: win.panel ? 1 : 0.45
                        spacing: 10
                        Segmented {
                            options: win.sizes
                            current: win.cardSize
                            onPicked: v => win.setSize(v)
                        }
                        Hint { text: "城市和当前天气总是显示；其余可单独开关，卡片高度随之变化" }
                        Repeater {
                            model: win.showGroups
                            delegate: RowLayout {
                                id: grp
                                required property var modelData
                                Layout.fillWidth: true
                                spacing: 12
                                FormLabel {
                                    text: grp.modelData.t
                                    Layout.alignment: Qt.AlignTop
                                    Layout.topMargin: 4
                                }
                                Flow {
                                    Layout.fillWidth: true
                                    spacing: 14
                                    Repeater {
                                        model: grp.modelData.items
                                        delegate: CheckBox {
                                            required property var modelData
                                            text: modelData.t
                                            checked: win.show.indexOf(modelData.k) >= 0
                                            onToggled: win.setShow(modelData.k, checked)
                                        }
                                    }
                                }
                            }
                        }
                    }
                }

                Section {
                    title: "显示"
                    CheckRow {
                        text: win.quoteMode === "off" ? "只显示天气画面，不显示卡片" : "不显示天气卡片"
                        desc: "桌面和锁屏上都不画天气卡片，它的位置和卡片内容不起作用" + (win.quoteMode === "off" ? "" : "；每日一句照常显示")
                        checked: !win.panel
                        onToggled: on => win.panel = !on
                    }
                    CheckRow {
                        enabled: win.panel
                        opacity: win.panel ? 1 : 0.45
                        text: win.quoteMode === "off" ? "锁屏上只显示天气，不显示卡片" : "锁屏上不显示天气卡片"
                        desc: "锁屏时天气卡片淡出，回到桌面再显示"
                        checked: !win.lockPanel
                        onToggled: on => win.lockPanel = !on
                    }
                }
                    }

                    ColumnLayout {
                        Layout.fillWidth: !pageWrap.wide
                        Layout.preferredWidth: pageWrap.wide ? pageWrap.rightW : -1
                        Layout.alignment: Qt.AlignTop
                        spacing: 12

                        PosPanel { thumbW: pageWrap.thumbW }
                    }
                }

                // ================ 页签 2：每日一句 ================
                GridLayout {
                    visible: win.activeTab === "quote"
                    Layout.fillWidth: true
                    columns: pageWrap.wide ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 12

                        Section {
                            title: "显示与句子"
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 8
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    FormLabel { text: "显示" }
                                    Segmented {
                                        options: win.quoteModes
                                        current: win.quoteMode
                                        onPicked: v => win.setQuoteMode(v)
                                    }
                                }
                                Hint {
                                    Layout.leftMargin: win.formIndent
                                    text: "每天零点自动换一句。句子来自一言（hitokoto.cn），连不上网时用内置句；想用自己的句子，把“每日一句.txt”放进 /etc/wwp/（一行一句，出处写在“ — ”后面）"
                                }
                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: win.quoteMode !== "off"
                                    spacing: 12
                                    FormLabel { text: "操作" }
                                    Button {
                                        text: "换一句"
                                        enabled: !backend.busy && win.quoteMode !== "off"
                                        onClicked: win.nextQuote()
                                    }
                                    Hint {
                                        text: "立即保存配置并通知壁纸更换新句子"
                                    }
                                }
                            }
                        }

                        Section {
                            title: "外观与字体"
                            ColumnLayout {
                                Layout.fillWidth: true
                                Layout.minimumWidth: 0
                                enabled: win.quoteMode !== "off"
                                opacity: win.quoteMode !== "off" ? 1 : 0.45
                                spacing: 12

                                CheckRow {
                                    text: "显示卡片背景"
                                    desc: "开启时使用固定 336 px 毛玻璃卡片；关闭后去掉背景和边框，长度够时与出处排成一行，宽度可自由调节"
                                    checked: win.quoteBg
                                    onToggled: on => win.quoteBg = on
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    visible: !win.quoteBg
                                    spacing: 10
                                    FormLabel { text: "宽度"; w: win.labelW2 }
                                    Slider {
                                        Layout.fillWidth: true
                                        implicitHeight: handle ? handle.height : 24
                                        from: win.cardW
                                        to: Math.max(1200, win.screenW)
                                        stepSize: 8
                                        snapMode: Slider.SnapAlways
                                        highlightedPassedGroove: true
                                        value: win.quoteWidth
                                        onMoved: win.quoteWidth = Math.round(value)
                                    }
                                    Label {
                                        text: win.quoteWidth + " px"
                                        Layout.preferredWidth: 56
                                        horizontalAlignment: Text.AlignRight
                                        opacity: 0.75
                                    }
                                    Button {
                                        flat: true
                                        text: "默认"
                                        enabled: win.quoteWidth !== win.defQuoteW
                                        onClicked: win.quoteWidth = win.defQuoteW
                                    }
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    FormLabel { text: "字体大小"; w: win.labelW2 }
                                    Slider {
                                        Layout.fillWidth: true
                                        implicitHeight: handle ? handle.height : 24
                                        from: 12
                                        to: 48
                                        stepSize: 1
                                        snapMode: Slider.SnapAlways
                                        highlightedPassedGroove: true
                                        value: win.effectiveQuoteFontSize
                                        onMoved: win.quoteFontSize = Math.round(value)
                                    }
                                    Label {
                                        text: win.effectiveQuoteFontSize + " px"
                                        Layout.preferredWidth: 56
                                        horizontalAlignment: Text.AlignRight
                                        opacity: 0.75
                                    }
                                    Button {
                                        flat: true
                                        text: "默认"
                                        enabled: win.quoteFontSize !== 0
                                        onClicked: win.quoteFontSize = 0
                                    }
                                }
                                Hint {
                                    Layout.leftMargin: win.labelW2 + 10
                                    text: "无卡片背景默认 20 px（与锁屏日期一致），有卡片背景默认 16 px；多行时出处字号自动按比例缩放"
                                }

                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 10
                                    FormLabel { text: "字体颜色"; w: win.labelW2 }
                                    Row {
                                        spacing: 8
                                        Repeater {
                                            model: win.quoteColors
                                            delegate: Item {
                                                id: sw
                                                required property string modelData
                                                readonly property bool picked: win.quoteColor.trim().toLowerCase() === modelData
                                                width: 26
                                                height: 26
                                                Rectangle {
                                                    anchors.fill: parent
                                                    radius: 13
                                                    color: "transparent"
                                                    border.width: sw.picked ? 2 : 0
                                                    border.color: win.accent
                                                }
                                                Rectangle {
                                                    anchors.centerIn: parent
                                                    width: 18
                                                    height: 18
                                                    radius: 9
                                                    color: sw.modelData
                                                    border.width: 1
                                                    border.color: win.fade(win.ink, 0.25)
                                                }
                                                MouseArea {
                                                    anchors.fill: parent
                                                    cursorShape: Qt.PointingHandCursor
                                                    onClicked: win.quoteColor = sw.modelData
                                                }
                                            }
                                        }
                                    }
                                    TextField {
                                        Layout.preferredWidth: 104
                                        placeholderText: "#ffffff"
                                        text: win.quoteColor
                                        onTextEdited: win.quoteColor = text
                                    }
                                    Button {
                                        flat: true
                                        text: "默认"
                                        enabled: win.quoteColor.trim().toLowerCase() !== "#ffffff"
                                        onClicked: win.quoteColor = "#ffffff"
                                    }
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: !pageWrap.wide
                        Layout.preferredWidth: pageWrap.wide ? pageWrap.rightW : -1
                        Layout.alignment: Qt.AlignTop
                        spacing: 12

                        PosPanel { thumbW: pageWrap.thumbW }
                    }
                }

                // ================ 页签 3：天气画面 ================
                GridLayout {
                    visible: win.activeTab === "scene"
                    Layout.fillWidth: true
                    columns: pageWrap.wide ? 2 : 1
                    columnSpacing: 12
                    rowSpacing: 12

                    ColumnLayout {
                        Layout.fillWidth: true
                        Layout.alignment: Qt.AlignTop
                        spacing: 12
                Section {
                    title: "天气画面"
                    ColumnLayout {
                        Layout.fillWidth: true
                        spacing: 8
                        Segmented {
                            options: win.modes
                            current: win.mode
                            onPicked: v => win.setMode(v)
                        }
                        Hint { text: win.modeInfo.d }
                    }

                    // 底层壁纸（叠加、极简）：文件名 + 换图；叠加时再加天空、云的不透明度
                    RowLayout {
                        visible: win.mode !== "weather"
                        Layout.fillWidth: true
                        spacing: 10
                        ColumnLayout {
                            Layout.fillWidth: true
                            spacing: 2
                            Label { text: win.mode === "overlay" ? "底层壁纸" : "平时显示的壁纸" }
                            Label {
                                Layout.fillWidth: true
                                elide: Text.ElideMiddle
                                opacity: 0.6
                                font: D.DTK.fontManager.t9
                                text: win.backdrop !== "" ? win.fileName(win.backdrop) : win.mode === "minimal" ? "系统默认壁纸" : "还没选"
                            }
                        }
                        Button {
                            visible: win.mode === "minimal" && win.backdrop !== ""
                            flat: true
                            text: "用系统默认"
                            onClicked: {
                                win.backdrop = ""
                                win.pendingImage = ""
                            }
                        }
                        Button {
                            text: win.backdrop === "" && win.mode === "overlay" ? "选择壁纸…" : "更换…"
                            highlighted: win.backdrop === "" && win.mode === "overlay"
                            onClicked: {
                                win.wallTab = win.solidWalls.indexOf(win.backdrop) >= 0 ? "solid" : "image"
                                wallDialog.show()
                            }
                        }
                    }
                    GridLayout {
                        visible: win.mode === "overlay"
                        Layout.fillWidth: true
                        columns: 3
                        columnSpacing: 10
                        rowSpacing: 14
                        Label { text: "天空" }
                        Slider {
                            Layout.fillWidth: true
                            implicitHeight: handle ? handle.height : 24   // 同 FpsSlider：和左右的文字对齐
                            from: 0.05; to: 1; stepSize: 0.05
                            highlightedPassedGroove: true
                            value: win.skyOpacity
                            onMoved: win.skyOpacity = value
                        }
                        Label {
                            text: win.pct(win.skyOpacity) + "%"
                            Layout.preferredWidth: 40
                            horizontalAlignment: Text.AlignRight
                        }
                        Label { text: "云" }
                        Slider {
                            Layout.fillWidth: true
                            implicitHeight: handle ? handle.height : 24
                            from: 0.1; to: 1; stepSize: 0.05
                            highlightedPassedGroove: true
                            value: win.cloudAlpha
                            onMoved: win.cloudAlpha = value
                        }
                        Label {
                            text: win.pct(win.cloudAlpha) + "%"
                            Layout.preferredWidth: 40
                            horizontalAlignment: Text.AlignRight
                        }
                    }
                    RowLayout {
                        visible: win.mode === "overlay"
                        Layout.fillWidth: true
                        Hint { text: "不透明度越小，壁纸越清楚。实际的天空颜色随时间和天气变" }
                        Button {
                            flat: true
                            text: "恢复默认"
                            enabled: win.pct(win.skyOpacity) !== win.pct(win.defSky) || win.pct(win.cloudAlpha) !== win.pct(win.defCloud)
                            onClicked: {
                                win.skyOpacity = win.defSky
                                win.cloudAlpha = win.defCloud
                            }
                        }
                    }


                            Divider {}
                            CheckRow {
                                text: "节日装饰与彩蛋"
                                desc: "春节、中秋、圣诞等节日的装饰，和一些小彩蛋"
                                checked: win.festive
                                onToggled: on => win.festive = on
                            }
                        }
                        Section {
                            title: "刷新与性能"
                            RowLayout {
                                Layout.fillWidth: true
                                spacing: 12
                                FormLabel { text: "刷新间隔"; w: win.labelW2 }
                                SpinBox {
                                    Layout.preferredWidth: 140   // DTK 的 SpinBox 不限宽会撑满整行
                                    from: 5; to: 180; stepSize: 5
                                    editable: true
                                    value: win.refreshMin
                                    onValueModified: win.refreshMin = value
                                }
                                Label { text: "分钟"; Layout.fillWidth: true }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    FormLabel { text: "播放动画"; w: win.labelW2 }
                                    SpinBox {
                                        Layout.preferredWidth: 140
                                        from: 5; to: 3600; stepSize: 5
                                        editable: true
                                        value: win.playSeconds
                                        onValueModified: win.playSeconds = value
                                    }
                                    Label { text: "秒"; Layout.fillWidth: true }
                                }
                                Hint {
                                    Layout.leftMargin: win.labelW2 + 12
                                    text: (win.mode === "minimal" ? "极简模式每段天气动画、" : "") + "雨后转晴时的彩虹都播这么久"
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    FormLabel { text: "雨雪帧率"; w: win.labelW2 }
                                    FpsSlider {
                                        from: 5; to: 60
                                        fps: win.fps
                                        onPicked: v => win.fps = v
                                    }
                                }
                                Hint {
                                    Layout.leftMargin: win.labelW2 + 12
                                    text: "下雨、下雪、打雷时按它画，越高越流畅、越费 CPU。默认 " + win.defFps + " fps"
                                }
                            }
                            ColumnLayout {
                                Layout.fillWidth: true
                                spacing: 2
                                RowLayout {
                                    Layout.fillWidth: true
                                    spacing: 12
                                    FormLabel { text: "云的帧率"; w: win.labelW2 }
                                    FpsSlider {
                                        from: 1; to: win.maxCloudFps
                                        fps: win.cloudFps
                                        onPicked: v => win.cloudFps = v
                                    }
                                }
                                Hint {
                                    Layout.leftMargin: win.labelW2 + 12
                                    text: "云飘得慢，默认 " + win.defCloudFps + " fps 就够；调高更细腻，也更费 CPU"
                                }
                            }
                        }
                    }

                    ColumnLayout {
                        Layout.fillWidth: !pageWrap.wide
                        Layout.preferredWidth: pageWrap.wide ? pageWrap.rightW : -1
                        Layout.alignment: Qt.AlignTop
                        spacing: 12

                        Section {
                            title: "画面预览"
                            ScreenPreview {
                                interactive: false
                                thumbW: pageWrap.thumbW
                            }
                            Hint {
                                text: "调底层壁纸或天空、云的不透明度时，预览图实时更新"
                            }
                        }
                    }
                }

                Hint {
                    Layout.leftMargin: 4
                    text: "配置文件是 " + backend.configPath + "，也可以直接手改（字段见 README），保存后几秒内生效"
                }
            }
        }
    }

    footer: Pane {
        z: 10
        padding: 12
        leftPadding: 24
        rightPadding: 24
        background: Rectangle {
            color: win.palette.window
            Rectangle {
                width: parent.width
                height: 1
                color: win.lineColor
            }
        }
        ColumnLayout {
            anchors.left: parent.left
            anchors.right: parent.right
            spacing: 8
            Label {
                Layout.fillWidth: true
                visible: text !== ""
                wrapMode: Text.Wrap
                readonly property bool showProblem: win.problem !== "" && win.dirty
                color: showProblem || win.statusError ? win.errorColor : win.ink
                text: showProblem ? win.problem : win.status
            }
            RowLayout {
                Layout.fillWidth: true
                spacing: 8
                Rectangle {
                    visible: win.wallState.ok
                    implicitWidth: 8
                    implicitHeight: 8
                    radius: 4
                    color: win.wallState.desktop && win.wallState.lockscreen ? "#2bb673" : "#e8a33d"
                }
                Label {
                    visible: win.wallState.ok
                    opacity: 0.75
                    text: win.wallState.desktop && win.wallState.lockscreen ? "桌面和锁屏都在用天气壁纸"
                          : win.wallState.desktop ? "桌面在用天气壁纸，锁屏没有"
                          : win.wallState.lockscreen ? "锁屏在用天气壁纸，桌面没有" : "现在没在用天气壁纸"
                }
                Button {
                    visible: win.wallState.ok && !(win.wallState.desktop && win.wallState.lockscreen)
                    enabled: !backend.busy
                    text: "设为桌面和锁屏壁纸"
                    onClicked: backend.useWeatherWallpaper()
                }
                Item { Layout.fillWidth: true }
                Button {
                    text: "还原"
                    enabled: win.dirty && !backend.busy
                    onClicked: win.loadCfg()
                }
                Button {
                    text: backend.busy ? "保存中…" : "应用"
                    highlighted: true
                    enabled: win.dirty && !backend.busy && win.problem === ""
                    onClicked: win.save()
                }
            }
        }
    }
}
