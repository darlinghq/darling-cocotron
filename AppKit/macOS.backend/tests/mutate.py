#!/usr/bin/env python3
import os; here = os.path.dirname(os.path.abspath(__file__))  # the mutation check is that of the CoreGraphics half, run here
exec(compile(open(os.path.join(here, "../../../CoreGraphics/macOS.backend/tests/mutate.py")).read(), os.path.join(here, "mutate.py"), "exec"))
