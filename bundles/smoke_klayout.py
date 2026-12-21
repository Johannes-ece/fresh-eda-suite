# fresh-eda-suite bundle smoke test: KLayout's Python, a layout and a region operation.
import sys

import pya

layout = pya.Layout()
top = layout.create_cell("TOP")
layer = layout.layer(1, 0)
top.shapes(layer).insert(pya.Box(0, 0, 1000, 200))
region = pya.Region(top.begin_shapes_rec(layer))
print(f"python {sys.version.split()[0]} area={region.area()}")
assert region.area() == 200_000
