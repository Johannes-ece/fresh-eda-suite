# fresh-eda-suite bundle smoke test: KLayout's Ruby, a layout and a region operation.
# The JSON library first: DRC decks (the IHP open PDK's among them) require it.
require "json"
raise "json does not round-trip" unless JSON.parse(JSON.generate({ "a" => [1, 2] })) == { "a" => [1, 2] }
# A Ruby new enough for the decks (Array#filter_map: Ruby 2.7).
raise "ruby #{RUBY_VERSION} has no filter_map" unless [1, nil].filter_map { |x| x } == [1]
layout = RBA::Layout.new
top = layout.create_cell("TOP")
layer = layout.layer(1, 0)
top.shapes(layer).insert(RBA::Box.new(0, 0, 1000, 200))
top.shapes(layer).insert(RBA::Box.new(0, 0, 200, 1000))
region = RBA::Region.new(top.begin_shapes_rec(layer)).merged
narrow = region.width_check(300)
puts "ruby #{RUBY_VERSION} area=#{region.area} width_violations=#{narrow.size}"
raise "unexpected area" unless region.area == 360_000
