#!/usr/bin/env python3
"""Write GuideView.nib for appkit-nib-view-layout-guides.m: a 200x100 view that archives a layout guide
(identifier GuideIdentifier) under NSViewLayoutGuides, a 10x10 subview, and constraints that place the guide
(left 20, width 40, full height) and centre the subview on it.
usage: appkit-nib-view-layout-guides.py OUTPUT_DIR"""
import os
import sys

from nibfixture import RESPONDER, write_nib

LEFT, WIDTH, HEIGHT, CENTER_X, CENTER_Y, TOP = 1, 7, 8, 9, 10, 3


def constraint(a, first, first_attribute, second=None, second_attribute=0, constant=0.0):
    fields = {"NSFirstItem": first, "NSFirstAttribute": first_attribute, "NSConstant": constant}
    if second is not None:
        fields["NSSecondItem"] = second
        fields["NSSecondAttribute"] = second_attribute
    return a.obj("NSLayoutConstraint", ["NSObject"], **fields)


def build(a, owner):
    guide = a.obj("NSLayoutGuide", ["NSObject"], NSFrame=a.add("{{0, 0}, {0, 0}}"),
                  NSLayoutGuideIdentifier=a.add("GuideIdentifier"))
    child = a.obj("NSView", RESPONDER, NSFrame=a.add("{{0, 0}, {10, 10}}"), NSDoNotTranslateAutoresizingMask=True)
    parent = a.add(None)
    constraints = [
        constraint(a, guide, LEFT, parent, LEFT, 20.0),
        constraint(a, guide, WIDTH, constant=40.0),
        constraint(a, guide, TOP, parent, TOP),
        constraint(a, guide, HEIGHT, parent, HEIGHT),
        constraint(a, child, WIDTH, constant=10.0),
        constraint(a, child, HEIGHT, constant=10.0),
        constraint(a, child, CENTER_X, guide, CENTER_X),
        constraint(a, child, CENTER_Y, guide, CENTER_Y),
    ]
    a.objects[parent.data] = {"$class": a.cls("NSView", RESPONDER),
                              "NSFrame": a.add("{{0, 0}, {200, 100}}"),
                              "NSSubviews": a.array([child]),
                              "NSViewLayoutGuides": a.array([guide]),
                              "NSViewConstraints": a.array(constraints)}
    a.objects[child.data]["NSSuperview"] = parent
    return [parent], []


write_nib(os.path.join(sys.argv[1], "GuideView.nib"), build)
