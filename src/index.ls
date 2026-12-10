module.exports =
  pkg:
    name: 'wordcloud', version: '0.0.8'
    # lite: 不帶 d3 的 base ( 見 @plotdb/chart utils )
    extend: {name: "@makechart/base", version: "^0.2.2", path: "lite/index.html"}
    # d3-cloud 的 build 已內含 d3-dispatch, 不需要 d3 core
    dependencies: [
      {name: "d3-cloud", version: "1.2.5", path: "build/d3.layout.cloud.js", async: false}
      {name: "@xlfont/load", version: "main"}
    ]

  init: ({root, ctx, pubsub}) ->
    pubsub.fire \init, mod: mod({ctx}), layout: false
      .then ~> it.0

mod = ({ctx, root}) ->
  {d3, ldcolor, chart, xfl} = ctx
  {scale: Scale, color: {turbo, discrete}, anim: {join}} = chart.utils
  # 同 d3.randomLcg ( 移植自 d3-random, ISC )
  lcg = (seed) ->
    [mul, inc, eps] = [0x19660D, 0x3C6EF35F, 1 / 0x100000000]
    state = (if 0 <= seed and seed < 1 => seed / eps else Math.abs(seed)) .|. 0
    -> eps * ((state := (mul * state + inc) .|. 0) .>>>. 0)
  # 同 d3.extent: 略過 null / NaN
  extent = (list) ->
    vs = list.filter -> it? and +it >= +it
    if vs.length => [vs.reduce(((a,b) -> if b < a => b else a)), vs.reduce(((a,b) -> if b > a => b else a))]
    else [undefined, undefined]
  # 扣掉 margin 後的排版範圍
  area = ({cfg, box}) ->
    m = Math.max(0, +cfg.margin or 0)
    {m, width: Math.max(0, box.width - 2 * m), height: Math.max(0, box.height - 2 * m)}
  # 形狀: 預設的幾種 ( svg, viewBox 貼齊形狀 ), 或用戶上傳的圖 ( svg / png 都可, 畫到 canvas 上取遮罩 )
  shape-svg = (inner, vb) ->
    [, , w, h] = vb.split(' ').map -> +it
    svg = """<svg xmlns="http://www.w3.org/2000/svg" viewBox="#vb" width="#{w * 10}" height="#{h * 10}">#inner</svg>"""
    "data:image/svg+xml;base64,#{btoa svg}"
  star = ->
    pts = [0 til 10].map (k) ->
      r = if k % 2 => 20 else 50
      a = (-90 + 36 * k) * Math.PI / 180
      "#{(50 + r * Math.cos a).toFixed 2},#{(50 + r * Math.sin a).toFixed 2}"
    shape-svg """<polygon points="#{pts.join ' '}"/>""", "2.45 0 95.1 90.45"
  shape-presets =
    circle: -> shape-svg """<circle cx="50" cy="50" r="50"/>""", "0 0 100 100"
    heart: -> shape-svg """<path d="M50 92C20 70 0 52 0 30C0 13 13 2 28 2C38 2 46 8 50 16C54 8 62 2 72 2C87 2 100 13 100 30C100 52 80 70 50 92Z"/>""", "0 2 100 90"
    star: star
    cloud: -> shape-svg """<circle cx="30" cy="60" r="22"/><circle cx="50" cy="42" r="28"/><circle cx="72" cy="58" r="24"/><rect x="30" y="58" width="42" height="24"/>""", "8 14 88 68"
  shape-url = (cfg) ->
    s = cfg.shape or {}
    if (f = (s.image or []).0) and f.dataurl => return f.dataurl
    if shape-presets[s.preset] => return that!
    null
  load-image = (url) -> new Promise (res, rej) ->
    img = new Image!
    img.onload = -> res img
    img.onerror = rej
    img.src = url
  # 把圖等比縮放置中畫進 W x H ( 格點 ) 的 canvas, 取出形狀內外: 有透明區就看透明度, 沒有就把近白色當成形狀外
  shape-mask = ({img, W, H}) ->
    iw = img.naturalWidth or W
    ih = img.naturalHeight or H
    k = Math.min(W / iw, H / ih)
    fit = {w: iw * k, h: ih * k}
    fit <<< x: (W - fit.w) / 2, y: (H - fit.h) / 2
    cv = document.createElement \canvas
    cv <<< width: W, height: H
    ctx = cv.getContext \2d, {willReadFrequently: true}
    ctx.drawImage img, fit.x, fit.y, fit.w, fit.h
    px = ctx.getImageData(0, 0, W, H).data
    # 縮放置中後四周一定是透明的, 所以只看形狀範圍內有沒有透明
    alpha = false
    for y from Math.ceil(fit.y) til Math.floor(fit.y + fit.h) by 1
      for x from Math.ceil(fit.x) til Math.floor(fit.x + fit.w) by 1
        if px[(y * W + x) * 4 + 3] < 128 => alpha = true; break
      if alpha => break
    mask = new Uint8Array W * H
    for i from 0 til W * H
      j = i * 4
      mask[i] = if px[j + 3] < 128 => 0
      else if alpha => 1
      else if (px[j] + px[j + 1] + px[j + 2]) / 3 < 240 => 1 else 0
    {mask, fit}
  # 一個詞的點陣 ( 格點, 以文字錨點為原點 ). hit: 加上 padding 後的點, 用來檢查碰撞; ink: 字本身, 排進去後蓋到 board 上
  sprite = ({ctx, cv, d, g, pad, font}) ->
    size = d.size / g
    ctx.font = "#{size}px #{font}"
    tw = ctx.measureText(d.text).width
    R = Math.ceil(Math.hypot(tw / 2, size)) + pad + 2
    L = 2 * R
    cv <<< width: L, height: L
    ctx.font = "#{size}px #{font}"
    ctx <<< textAlign: \center, textBaseline: \alphabetic, fillStyle: \#000
    ctx.translate R, R
    ctx.rotate d.rotate * Math.PI / 180
    ctx.fillText d.text, 0, 0
    px = ctx.getImageData(0, 0, L, L).data
    ink = new Uint8Array L * L
    for i from 0 til L * L => if px[i * 4 + 3] => ink[i] = 1
    # padding: 先橫向再縱向做 max filter
    hit = ink
    if pad > 0 =>
      tmp = new Uint8Array L * L
      for y from 0 til L
        for x from 0 til L => if ink[y * L + x] =>
          for k from Math.max(0, x - pad) to Math.min(L - 1, x + pad) => tmp[y * L + k] = 1
      hit = new Uint8Array L * L
      for y from 0 til L
        for x from 0 til L => if tmp[y * L + x] =>
          for k from Math.max(0, y - pad) to Math.min(L - 1, y + pad) => hit[k * L + x] = 1
    pts = (bits) ->
      ret = []
      for y from 0 til L
        for x from 0 til L => if bits[y * L + x] => ret.push x - R, y - R
      ret
    h = pts hit
    if !h.length => return null
    xs = [h[i] for i from 0 til h.length by 2]
    ys = [h[i] for i from 1 til h.length by 2]
    {hit: h, ink: pts(ink), x0: Math.min(...xs), x1: Math.max(...xs), y0: Math.min(...ys), y1: Math.max(...ys)}
  # 有形狀時用的排版 ( d3-cloud 只能排在長方形裡 ): 形狀外先標成已佔用, 由形狀重心沿螺旋往外找空位
  # 和 d3-cloud 一樣由大到小排, 排不進去的詞不回傳. 回傳的 x, y 是相對排版範圍中心的 px
  shape-layout = ({words, width, height, W, H, g, mask, padding, font, rng}) ->
    board = new Uint8Array W * H
    [sx, sy, n] = [0, 0, 0]
    for i from 0 til W * H
      if mask[i] => sx += i % W; sy += Math.floor(i / W); n++
      else board[i] = 1
    if !n => return []
    [cx, cy] = [sx / n, sy / n]
    cv = document.createElement \canvas
    ctx = cv.getContext \2d, {willReadFrequently: true}
    pad = Math.ceil(padding / g)
    max = Math.hypot W, H
    ret = []
    for d in words.slice!sort((a, b) -> b.size - a.size)
      if !(sp = sprite {ctx, cv, d, g, pad, font}) => continue
      x0 = cx + (rng! - 0.5) * W / 8
      y0 = cy + (rng! - 0.5) * H / 8
      dt = if rng! < 0.5 => 1 else -1
      t = 0
      while true
        tt = (t += dt) * 0.1
        [dx, dy] = [(W / H) * tt * Math.cos(tt), tt * Math.sin(tt)]
        if Math.min(Math.abs(dx), Math.abs(dy)) >= max => break
        x = Math.round(x0 + dx)
        y = Math.round(y0 + dy)
        if x + sp.x0 < 0 or x + sp.x1 >= W or y + sp.y0 < 0 or y + sp.y1 >= H => continue
        h = sp.hit
        ok = true
        for i from 0 til h.length by 2 => if board[(y + h[i + 1]) * W + x + h[i]] => ok = false; break
        if !ok => continue
        k = sp.ink
        for i from 0 til k.length by 2 => board[(y + k[i + 1]) * W + x + k[i]] = 1
        ret.push({} <<< d <<< {x: x * g - width / 2, y: y * g - height / 2})
        break
    ret
  # 自己排版 ( 有形狀, 或自動字級時 ): 取遮罩 ( 依網址與大小快取; 沒有形狀就是整個長方形 ) -> 自動字級時先估字級 -> 排
  # 載入圖片是非同步的, 期間設定又變了就放棄這一次
  # ( 寫成 closure 的函式: mod 上自訂的 method 不會掛到 chart 實例上 )
  get-mask = (c, url, W, H) ->
    key = "#W:#H:#{url or ''}"
    # 大小一直變 ( 拖拉改大小 ) 時不要一直累積
    if !c._masks or Object.keys(c._masks).length > 8 => c._masks = {}
    if c._masks[key] => return Promise.resolve that
    if !url =>
      mask = new Uint8Array(W * H).fill 1
      return Promise.resolve(c._masks[key] = {mask, fit: {x: 0, y: 0, w: W, h: H}})
    load-image(url).then (img) -> c._masks[key] = shape-mask {img, W, H}
  # 自動字級: 讓詞的總面積約佔形狀面積的 density, 由此直接算出縮放比例 ( 以 font.size 為上限 ), 不必反覆排版
  # 填滿優先: 小字排不下就算了. 詞的面積用 measureText 的寬乘字級估
  auto-scale = ({words, mask, g, font}) ->
    n = 0
    for i from 0 til mask.length => if mask[i] => n++
    cv = document.createElement \canvas
    ctx = cv.getContext \2d
    ctx.font = "100px #{font}"
    sum = words.reduce ((a, d) -> a + ctx.measureText(d.text).width / 100 * d.size * d.size), 0
    if !sum => return 1
    Math.min 1, Math.sqrt(density * n * g * g / sum)
  density = 0.8
  layout-run = (c, url) ->
    c.cloud.stop!
    c._shape-run = run = {}
    {width, height} = area c
    # 格點大小 ( px ): 碰撞檢查用的解析度, 越小越細但越慢
    g = 2
    [W, H] = [Math.max(1, Math.ceil(width / g)), Math.max(1, Math.ceil(height / g))]
    words = c.parsed.map ->
      a = c.cfg.cloud.rotate.angle or 0
      v = c.cfg.cloud.rotate.variant or 0
      {} <<< it <<< {size: c.cfg.font.size * it.value, rotate: a + v * (c.rng! * 2 - 1)}
    words.map (d, i) -> d._i = i
    padding = Math.max(0, +c.cfg.cloud.padding or 0)
    font = c.fonts.name!
    get-mask c, url, W, H
      .then ({mask, fit}) ->
        if c._shape-run != run => return
        lay = (k, rng) ->
          ws = if k == 1 => words else words.map -> {} <<< it <<< {size: it.size * k}
          shape-layout {words: ws, width, height, W, H, g, mask, font, rng, padding}
        if !c.cfg.font.auto => c.placed = lay 1, c.rng
        else
          # 估出的字級若讓大字 ( 前 10% ) 排不進去, 再縮一點重排, 最多三次
          k = auto-scale {words, mask, g, font}
          top = words.map((d, i) -> [d.size, i]).sort((a, b) -> b.0 - a.0).slice(0, Math.max(1, Math.round(words.length * 0.1)))
          for i from 0 til 4
            c.placed = lay k, lcg(1)
            ok = {}
            c.placed.map -> ok[it._i] = true
            if top.every(-> ok[it.1]) => break
            k *= 0.9
        c.shape = if url => {url, x: fit.x * g, y: fit.y * g, w: fit.w * g, h: fit.h * g} else null
        c.render!
      .catch (e) ->
        if c._shape-run != run => return
        console.warn "[wordcloud] failed to load the shape image", e
        c.placed = []
        c.shape = null
        c.render!
  # 範本的組合: name, label ( 依語系 ), raw ( 由範例詞產生資料 )
  sample-sets =
    # 字多且大小分布平均, 小字重複用一次來補空隙; 搭配形狀才看得出效果, 所以帶 cfg
    * name: \fill
      label: {en: "many words filling a heart", "zh-TW": "填滿愛心的大量文字"}
      cfg: {shape: {preset: \heart}, font: {size: 128, auto: true}, cloud: {padding: 1}}
      raw: (w) ->
        w.big.map((d, i) -> {text: d, value: 40 + 6 * i}) ++
        w.small.map((d, i) -> {text: d, value: 4 + (i * 7 % 13)}) ++
        w.small.map (d, i) -> {text: d, value: 1 + (i * 5 % 3)}
    * name: \mixed
      label: {en: "a few big words and many small ones", "zh-TW": "少數大字和一堆小字"}
      raw: (w) ->
        w.big.map((d, i) -> {text: d, value: 8 * i + 10}) ++ w.small.map (d, i) -> {text: d, value: 1 + (i % 7) * 0.4}
    * name: \few
      label: {en: "a few words, very different in size", "zh-TW": "幾個詞，大小差很多"}
      raw: (w) -> w.big.slice(0, 6).map (d, i) -> {text: d, value: [100 60 35 20 10 5][i]}
    * name: \even
      label: {en: "many words of similar size", "zh-TW": "很多大小相近的詞"}
      raw: (w) -> (w.big ++ w.small.slice(0, 50)).map (d, i) -> {text: d, value: 10 + (i % 5)}
  # 範例詞, 依語系
  sample-words =
    en:
      big: <[cover scandal seem consumption garbage hunter pepper west guilt conspiracy]>
      small: <[
        pupil boat muscle nightmare gene royalty salon difficult management brainstorm
        aid moving plaster cake issue realism subject speed railcar break
        grass collapse is leave retiree looting transaction copyright serve guard
        colony spell ask ranch cell sensation name default reflection pebble
        lantern orbit velvet meadow thistle ember quill harbor cinder willow
        fable prism nectar ripple sparrow cobalt dune juniper lattice marble
        nimbus oyster parcel quartz saffron tundra umbra vessel walnut yarrow
        zephyr anchor bramble canopy delta fern glacier hollow ivory jasmine
        kettle lagoon mosaic nutmeg opal pylon quiver raven sable timber
        upland violet wander xenon yonder zenith amber beacon cobble drift
        echo flint garnet heron inlet jetty kelp linen mango nomad
        olive pixel quokka relic shale tango ultra vapor wisp yodel
      ]>
    "zh-TW":
      big: <[封面 醜聞 消費 垃圾 獵人 胡椒 西方 罪惡感 陰謀 夢想]>
      small: <[
        學生 小船 肌肉 惡夢 基因 皇室 沙龍 困難 管理 腦力激盪
        援助 搬家 石膏 蛋糕 議題 寫實 主題 速度 車廂 休息
        草地 崩塌 離開 退休 交易 版權 服務 守衛 殖民 咒語
        牧場 細胞 感覺 名字 預設 倒影 卵石 燈籠 軌道 絲絨
        草原 薊花 餘燼 羽毛筆 港口 灰燼 柳樹 寓言 稜鏡 花蜜
        漣漪 麻雀 鈷藍 沙丘 杜松 格子 大理石 雨雲 牡蠣 包裹
        石英 番紅花 凍原 陰影 船隻 核桃 西風 船錨 荊棘 樹冠
        三角洲 蕨類 冰河 山谷 象牙 茉莉 水壺 潟湖 馬賽克 肉豆蔻
        蛋白石 電塔 箭筒 烏鴉 木材 高地 紫羅蘭 漫遊 遠方 天頂
        琥珀 燈塔 鵝卵石 漂流 回音 燧石 石榴石 蒼鷺 海灣 碼頭
        海帶 亞麻 芒果 遊牧 橄欖 像素 袋鼠 遺跡 頁岩 探戈
        蒸氣 輕煙 山歌 茶壺 書籤 雨傘 夜市 珍珠 紙鳶 月光
      ]>
  # 範本 ( 依 @plotdb/chart samples 草案 ): samples 回清單 ( label 依 lng ), sample 依 o.idx 回對應的資料, 沒帶或超出範圍回第 0 組
  # o.lng: 語系 ( 如 zh-TW, en ), zh 開頭用中文, 其它都回英文. 不依賴 this
  samples: (o = {}) ->
    zh = /^zh/i.test(o.lng or '')
    sample-sets.map (d) -> {name: d.name, label: if zh => d.label["zh-TW"] else d.label.en}
  sample: (o = {}) ->
    w = if /^zh/i.test(o.lng or '') => sample-words["zh-TW"] else sample-words.en
    idx = +o.idx
    set = sample-sets[if idx >= 0 and idx < sample-sets.length => Math.floor(idx) else 0]
    ret = raw: set.raw(w), binding: {value: {key: \value}, text: {key: \text}}
    if set.cfg => ret.cfg = set.cfg
    ret

  # 樣式預設集: 網站先把設定重設成預設值, 再深度合併 config. 所以只寫跟預設不同的部分
  styles:
    * id: \default, name: {en: "Default", "zh-TW": "預設"}, config: {}
    # 全部水平, 不旋轉, 最好讀
    * id: \horizontal, name: {en: "Horizontal", "zh-TW": "水平"}
      config: cloud: {rotate: {angle: 0, variant: 0}, padding: 3}
    # 排成圓形, 字級自動放到剛好塞滿
    * id: \circle, name: {en: "Circle", "zh-TW": "圓形"}
      config:
        shape: {preset: \circle}
        font: {size: 120, auto: true}
        cloud: {rotate: {variant: 0}}
    # 排成愛心, 後面淡淡畫出形狀
    * id: \heart, name: {en: "Heart", "zh-TW": "愛心"}
      config:
        shape: {preset: \heart, show: true, opacity: 0.08}
        font: {size: 120, auto: true}
    # 深色底配亮色: 預設的彩虹色階兩端 ( 深紅、深藍 ) 在深底上看不見, 換一組亮的
    * id: \dark, name: {en: "Dark", "zh-TW": "深色"}
      config:
        background: \#1d2125
        palette: {colors: <[#48cae4 #90e0ef #ffd166 #ff9f1c #ff5d8f]>}
        cloud: {padding: 3}
  config:
    palette: type: \palette, desc: {en: "colors of the words, picked by each word's value; without one, a rainbow scale is used", "zh-TW": "文字的配色，依各個詞的數值取色；沒有設定時使用彩虹色階"}
    color:
      random: type: \boolean, default: false, desc: {en: "color each word by its text instead of its value", "zh-TW": "依詞的文字決定顏色，而不是依數值"}
    background: type: \color, default: \#fff
    # base 會把它設成 root 的 padding; 排版時另外扣掉 ( svg 疊在左上角, 不受 padding 影響 )
    margin: type: \number, default: 0, min: 0, max: 200, step: 1, desc: {en: "space around the chart, in px", "zh-TW": "圖表四周的留白 ( px )"}
    font:
      size: type: \number, min: 1, max: 256, step: 1, default: 64, desc: {en: "font size of the largest word; others scale with the square root of their value ( px )", "zh-TW": "最大的詞的字級，其它詞依數值的平方根等比縮小 ( px )"}
      family: type: \font
      auto: type: \boolean, default: false, desc: {en: "pick the largest font size that fits every word into the chart ( or the shape ), up to the font size above", "zh-TW": "自動找出能把所有詞都排進圖表 ( 或形狀 ) 的最大字級，以上面的字級為上限"}
    cloud:
      padding: type: \number, default: 2, min: 0, max: 50, step: 1, desc: {en: "space between the words ( px )", "zh-TW": "詞與詞之間的間距 ( px )"}
      rotate:
        angle: type: \number, default: 0, min: 0 max: 360, step: 0.1, desc: {en: "base rotation of the words ( degrees )", "zh-TW": "文字的基本旋轉角度 ( 度 )"}
        variant: type: \number, default: 15, min: 0, max: 180, step: 0.1, desc: {en: "each word is rotated by a random extra angle within plus or minus this value ( degrees )", "zh-TW": "每個詞再隨機多轉正負這個角度以內 ( 度 )"}
    shape:
      preset: type: \choice, values: <[none circle heart star cloud]>, default: \none, desc: {en: "shape the words are kept inside; none fills the whole chart", "zh-TW": "文字排列的外框形狀；none 填滿整個圖表"}
      image: type: \upload, desc: {en: "image ( SVG or PNG ) used as the shape, overriding the preset; transparent areas are outside, or white areas when the image has no transparency", "zh-TW": "當作外框形狀的圖片 ( SVG 或 PNG )，會蓋過預設形狀；透明的地方算形狀外，圖片沒有透明區時則以白色的地方算形狀外"}
      show: type: \boolean, default: false, desc: {en: "draw the shape behind the words", "zh-TW": "在文字後面畫出形狀"}
      opacity: type: \number, default: 0.1, min: 0, max: 1, step: 0.01, desc: {en: "opacity of the drawn shape ( 0 to 1 )", "zh-TW": "畫出的形狀的不透明度 ( 0 到 1 )"}

  # 段落 ( tab ) 的說明, key 是段落的路徑. preset 的段落由 chart.utils.config.tabinfo 掛上來, 共用的 common 由核心補
  tabinfo:
    color: desc: {en: "how the words are colored", "zh-TW": "文字的上色方式"}
    cloud: desc: {en: "how the words are laid out in the cloud", "zh-TW": "文字雲裡文字的排列"}
    "cloud/rotate": desc: {en: "how much the words are rotated", "zh-TW": "文字的旋轉角度"}
    shape: desc: {en: "keep the words inside a shape, a preset one or an uploaded image", "zh-TW": "讓文字排在形狀裡，可用預設形狀或上傳圖片"}
  dimension:
    value: {type: \R, name: "size"}
    text: {type: \NCO, name: "name"}

  init: ->
    # 沒有 layout 時 svg 接在 base 的 layout 區塊後面, 會被擠到可視範圍外; 疊回左上角
    @svg.style <<< position: \absolute, left: 0, top: 0
    @tint = tint = new chart.utils.tint!
    @cloud = d3.layout.cloud!
    @cloud
      .canvas ~>
        ret = document.createElement \canvas
        ctx = ret.getContext \2d, {willReadFrequently: true}
        ret
      .rotate ~>
        a = @cfg.cloud.rotate.angle or 0
        v = @cfg.cloud.rotate.variant or 0
        a + v * (@rng! * 2 - 1)
      .fontSize ~> @cfg.font.size * it.value
      # 只畫排得進去的詞 ( end 給的 ), 排不進去的不畫; 不然會用上一次嘗試留下的座標畫到框外
      .on \end, (words) ~>
        @placed = words
        @render!
    @fonts =
      h: {},
      active: null
      name: ~> (@fonts.active or {}).name or (@cfg.font.family or {}).name or \arial
  parse: ->
    @parsed = @data.map ->
      ret = {} <<< it
      ret._value = ret.value
      ret.value = Math.sqrt(ret._value)
      ret
    @_max = Math.max.apply Math, @parsed.map -> it.value
    @parsed.map ~> it.value = it.value / @_max

    if @cfg.font.family and @cfg.font.family.isXl =>
      if !(font = @fonts.h[@cfg.font.family.path]) =>
        @fonts.h[@cfg.font.family.path] = {loading: true}
        xfl.load @cfg.font.family.path .then (font) ~>
          @fonts.h[@cfg.font.family.path] = @fonts.active = font
          if !font.sync => return
          font.sync @parsed.map(-> it.text).join('')
            .then ~>
              @resize!
              @render!
      if font and font.sync =>
        font.sync @parsed.map(-> it.text).join('')
          .then ~>
            @resize!
            @render!

  resize: ->
    # 排版與旋轉用固定種子的亂數: 同樣的資料與設定每次排出一樣的結果 ( 原本用 Math.random, 每次重排都不同 )
    @rng = lcg 1
    # 有形狀或自動字級時自己排, 否則用 d3-cloud
    if (url = shape-url @cfg) or @cfg.font.auto => return layout-run @, url
    @_shape-run = @shape = null
    @cloud
      .random @rng
      .padding Math.max(0, +@cfg.cloud.padding or 0)
      .size([area(@).width, area(@).height].map -> Math.round it)
      .words @parsed
      .font @fonts.name!
      .start!
    if @cfg.palette => @tint.set @cfg.palette.colors
  render: ->
    color = turbo
    if @cfg? and @cfg.palette =>
      color = discrete @cfg.palette.colors.map -> ldcolor.web(it.value or it)
    vext = extent @parsed.map -> it.value
    vscale = Scale.linear!domain vext .range [0,1]
    {m, width, height} = area @
    # 形狀底圖, 放在文字後面
    img = @svg.querySelector ':scope > image.shape'
    if @shape and @cfg.shape.show =>
      if !img =>
        img = document.createElementNS "http://www.w3.org/2000/svg", \image
        img.classList.add \shape
        @svg.insertBefore img, @svg.firstChild
      img.setAttribute \href, @shape.url
      img.setAttribute \preserveAspectRatio, \none
      img.setAttribute \x, @shape.x + m
      img.setAttribute \y, @shape.y + m
      img.setAttribute \width, @shape.w
      img.setAttribute \height, @shape.h
      img.setAttribute \opacity, @cfg.shape.opacity
    else if img => img.remove!
    tj = join root: @svg, tag: \text, data: (@placed or [])
    tj.exit.map -> it.remove!
    Array.from(@svg.querySelectorAll ':scope > text').map (n) ~>
      d = n.__data__
      n.setAttribute \transform, "translate(#{d.x + m + width / 2} #{d.y + m + height / 2}) rotate(#{d.rotate})"
      n.setAttribute \text-anchor, \middle
      n.setAttribute \font-size, d.size
      n.setAttribute \font-family, @fonts.name!
      n.setAttribute \fill, if @cfg.color.random => @tint.get d.text else color vscale d.value
      n.textContent = d.text
  tick: ->
