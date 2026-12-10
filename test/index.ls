# wordcloud 的 test case ( @makechart/viewer 的 mctest )
words = <[cover scandal seem consumption garbage hunter pepper west guilt conspiracy pupil boat muscle
  nightmare gene royalty salon difficult management brainstorm aid moving plaster cake issue realism]>
small = <[pebble lantern orbit velvet meadow thistle ember quill harbor cinder willow fable prism nectar ripple
  sparrow cobalt dune juniper lattice marble nimbus oyster parcel quartz saffron tundra umbra vessel walnut]>
mk = (n) -> raw: words.slice(0, n).map((text, i) -> {text, value: 1.5 * i + 10}), binding: {value: {key: \value}, text: {key: \text}}
# 排版是非同步的 ( d3-cloud 的 timer ), 等它跑完
layout = (c, ctx) -> ctx.wait 1500
# 上傳的形狀: 一個三角形的 svg
tri = "data:image/svg+xml;base64," + btoa('<svg xmlns="http://www.w3.org/2000/svg" viewBox="0 0 100 100" width="100" height="100"><path d="M50 0L100 100H0Z"/></svg>')

mctest.suite do
  size: [480, 360]
  data:
    many: mk 26
    few: mk 6
    # 大字加上一堆數值很小的字
    mixed: do
      raw: mk(26).raw ++ small.map((text, i) -> {text, value: 1 + (i % 5) * 0.5})
      binding: {value: {key: \value}, text: {key: \text}}
  cases:
    * name: "many", data: \many, steps: layout
    * name: "few", data: \few, steps: layout
    * name: "small-words", data: \mixed, steps: layout
    * name: "margin", data: \many, config: {margin: 60}, steps: layout
    * name: "padding", data: \many, config: {cloud: {padding: 10}}, steps: layout
    * name: "font-size", data: \many, config: {font: {size: 40}}, steps: layout
    * name: "rotate", data: \many, config: {cloud: {rotate: {angle: 30, variant: 30}}}, steps: layout
    * name: "random-color", data: \few, config: {color: {random: true}}, steps: layout
    * name: "palette", data: \few, config: {palette: {colors: <[#f00 #0a0 #00f]>}}, steps: layout
    * name: "shape-circle", data: \mixed, config: {shape: {preset: \circle}}, steps: layout
    * name: "shape-heart-show", data: \mixed, config: {shape: {preset: \heart, show: true}}, steps: layout
    * name: "shape-upload", data: \mixed, config: {shape: {preset: \circle, image: [{dataurl: tri}], show: true}}, steps: layout
    * name: "font-auto-heart", data: \mixed, config: {shape: {preset: \heart}, font: {size: 200, auto: true}}, steps: layout
    * name: "font-auto-rect", data: \mixed, config: {font: {size: 200, auto: true}}, steps: layout

# 樣式預設集 ( mod.styles ): 直接拿 mod 裡的 config 套, 跟網站一樣只合併部分設定. 套完要等重新排版
style = (id) -> (c) ->
  c.config c.mod.styles.find(-> it.id == id).config
  c.resize!
  c.render!
mctest.suite do
  size: [480, 360]
  data: {mixed: {raw: mk(26).raw ++ small.map((text, i) -> {text, value: 1 + (i % 5) * 0.5}), binding: {value: {key: \value}, text: {key: \text}}}}
  cases: <[default horizontal circle heart dark]>.map (id) ->
    name: "style-#id", data: \mixed, steps: [layout, style(id), layout]
