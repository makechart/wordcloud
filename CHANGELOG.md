# Change Logs

## v0.0.8

 - add style presets ( `mod.styles` ): `default`, `horizontal`, `circle`, `heart`, `dark` ( dark background with a bright palette )

## v0.0.7

 - add `shape`: keep the words inside a shape
   - `shape.preset`: `none` ( default, the whole chart ), `circle`, `heart`, `star`, `cloud`
   - `shape.image`: upload an image ( SVG or PNG ) as the shape, overriding the preset
   - `shape.show` / `shape.opacity`: draw the shape behind the words
   - words are laid out by our own bitmap layout when a shape is used; without a shape, d3-cloud is used as before
 - `samples(o)` / `sample(o)` ( @plotdb/chart samples spec ): four sample sets ( `fill`, `mixed`, `few`, `even` ), labels and words in English or Chinese ( zh-TW ) by `o.lng`. the default ( first ) one, `fill`, has many words and brings `cfg` ( heart shape, auto font size up to 128 )
 - add `font.auto`: fill the chart ( or the shape ) - the font size ( up to `font.size` ) is estimated from the area of
   the shape and of the words, so the words cover about 80% of it, and laid out once ( shrunk and laid out again,
   at most three times, if any of the top 10% words doesn't fit ). small words may be dropped. uses our own layout,
   with the whole chart as the shape when there is none
 - add test cases for shapes and `font.auto`


## v0.0.6

 - specify the `@makechart/base` version in `extend` ( `^0.2.2` ), instead of always loading the latest base ( main )


## v0.0.5

 - default `background` is white ( `#fff` )
 - default `cloud.rotate.variant` is 15
 - add `margin`: space around the chart ( px )
 - add `cloud.padding`: space between the words ( px, default 2 as before )
 - sample: a few large words plus many small ones
 - fix bug: words that didn't fit were still drawn, outside the chart. only placed words are drawn now
 - upgrade dependencies: `@plotdb/srcbuild` ^0.1.12, `fedep` 1.9.0, `@makechart/viewer` ^0.0.9
 - add test cases: `small-words`, `margin`, `padding`


## v0.0.4

 - add `tabinfo`: descriptions ( en / zh-TW ) of the config sections, shown on the section tabs in the makechart style panel ( needs @plotdb/chart >= 3.17.0 )


## v0.0.3

 - add `desc` ( en / zh-TW ) to the config items, shown under the label in the makechart style panel


## v0.0.2

 - extend the lite base ( `@makechart/base` `lite/index.html`, no d3 ): needs `@makechart/base` >= 0.2.0
   and `@plotdb/chart` >= 3.7.0
   d3 is replaced by `d3-cloud` 1.2.5
 - layout is seeded, so the same data always gives the same layout
 - fix bug: it didn't render. the svg is now positioned at the top left instead of being pushed below
   the base layout block
 - fix bug: `resize` threw when no palette is set
 - remove debug `console.log`
 - add test cases ( `test/index.ls`, run with `npm test` via `@makechart/viewer` )


## v0.0.1

init release
