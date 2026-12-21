# fresh-eda-suite bundle smoke test: KLayout's Ruby, a layout and a region operation.
layout = RBA::Layout.new
top = layout.create_cell("TOP")
layer = layout.layer(1, 0)
top.shapes(layer).insert(RBA::Box.new(0, 0, 1000, 200))
top.shapes(layer).insert(RBA::Box.new(0, 0, 200, 1000))
region = RBA::Region.new(top.begin_shapes_rec(layer)).merged
narrow = region.width_check(300)
puts "ruby #{RUBY_VERSION} area=#{region.area} width_violations=#{narrow.size}"
raise "unexpected area" unless region.area == 360_000
