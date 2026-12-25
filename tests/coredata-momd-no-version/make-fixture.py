#!/usr/bin/env python3
# Writes Model.momd: a compiled model package of one version, in the layout momc gives a model with no
# other version: a keyed archive Model.mom (root NSManagedObjectModel, entities that refer back to
# the model and to each other through a pair of inverse relationships) and a VersionInfo.plist with
# the version hashes only, without NSManagedObjectModel_CurrentVersionName.
import os, plistlib, sys
from plistlib import UID

objs = ["$null"]
def add(o):
    objs.append(o)
    return UID(len(objs) - 1)
def cls(name, *supers):
    return add({"$classname": name, "$classes": [name, *supers, "NSObject"]})

c_dict = cls("NSMutableDictionary", "NSDictionary")
c_arr = cls("NSArray")
c_str_attr = cls("NSAttributeDescription", "NSPropertyDescription")
c_rel = cls("NSRelationshipDescription", "NSPropertyDescription")
c_ent = cls("NSEntityDescription")
c_model = cls("NSManagedObjectModel")
c_fetch_idx = cls("NSFetchIndexDescription")
c_fetch_elt = cls("NSFetchIndexElementDescription")
c_set = cls("NSSet")
c_plain_dict = cls("NSDictionary")

def mdict(d):
    keys = [add(k) for k in d]
    return add({"NS.keys": keys, "NS.objects": list(d.values()), "$class": c_dict})

def reserve():
    objs.append(None)
    return UID(len(objs) - 1)

model = reserve()
parent, child = reserve(), reserve()
names = {"Parent": add("Parent"), "Child": add("Child")}
a_title, a_note, a_when = reserve(), reserve(), reserve()
r_children, r_parent = reserve(), reserve()
userinfo = add({"NS.keys": [], "NS.objects": [], "$class": c_plain_dict})
empty_arr = add({"NS.objects": [], "$class": c_arr})
empty_dict = mdict({})

def attr(slot, entity, name, atype, vclass, optional):
    d = {"NSEntity": entity, "NSPropertyName": add(name), "NSRenamingIdentifier": add(name),
         "NSAttributeType": atype, "NSAttributeValueClassName": add(vclass),
         "NSDefaultValue": UID(0), "NSValueTransformerName": UID(0), "NSFlagsKey": 0,
         "_P": 243 if optional else 241, "$class": c_str_attr}
    if optional:
        d["NSIsOptional"] = True
    objs[slot.data] = d

attr(a_title, parent, "title", 700, "NSString", False)
attr(a_note, parent, "note", 700, "NSString", True)
attr(a_when, child, "when", 900, "NSDate", False)

def rel(slot, entity, dest, inverse, name, inv_name, dest_name, rule, maxc, optional):
    d = {"NSEntity": entity, "NSDestinationEntity": dest, "NSInverseRelationship": inverse,
         "NSPropertyName": add(name), "NSRenamingIdentifier": add(name),
         "_NSInverseRelationshipName": add(inv_name), "_NSDestinationEntityName": add(dest_name),
         "NSDeleteRule": rule, "NSMinCount": 0, "NSMaxCount": maxc, "_P": 241, "$class": c_rel}
    if optional:
        d["NSIsOptional"] = True
    objs[slot.data] = d

rel(r_children, parent, child, r_parent, "children", "owner", "Child", 2, 0, True)
rel(r_parent, child, parent, r_children, "owner", "children", "Parent", 1, 1, False)

def index(entity, name, prop):
    elt = reserve()
    idx = add({"NSIndexName": add(name), "NSPartialIndexPredicate": UID(0),
               "NSIndexElements": add({"NS.objects": [elt], "$class": c_arr}), "NSEntity": entity,
               "$class": c_fetch_idx})
    objs[elt.data] = {"NSPropertyName": add(prop), "NSFetchIndexElementType": 0,
                      "NSFetchIndexDescription": idx, "NSAscending": True, "$class": c_fetch_elt}
    return idx

def entity(slot, name, cname, props):
    objs[slot.data] = {
        "NSEntityName": names[name], "NSRenamingIdentifier": names[name],
        "NSClassNameForEntity": add(cname), "NSManagedObjectModel": model,
        "NSProperties": mdict({objs[p.data]["NSPropertyName"].data and objs[objs[p.data]["NSPropertyName"].data]: p for p in props}),
        "NSUserInfo": userinfo, "NSVersionHashModifier": UID(0), "NSSuperentity": UID(0),
        "NSSubentities": empty_dict, "NSCompoundIndexes": empty_arr,
        "NSFetchIndexDescriptions": add({"NS.objects": [index(slot, "by" + name, "title" if name == "Parent" else "when")],
                                         "$class": c_arr}),
        "$class": c_ent}

entity(parent, "Parent", "Parent", [a_title, a_note, r_children])
entity(child, "Child", "Child", [a_when, r_parent])
objs[model.data] = {"NSEntities": mdict({"Parent": parent, "Child": child}),
                    "NSFetchRequestTemplates": UID(0),
                    "NSVersionIdentifiers": add({"NS.objects": [], "$class": c_set}),
                    "$class": c_model}

out = sys.argv[1]
os.makedirs(out, exist_ok=True)
with open(os.path.join(out, "Model.mom"), "wb") as f:
    plistlib.dump({"$version": 100000, "$archiver": "NSKeyedArchiver", "$top": {"root": model},
                   "$objects": objs}, f, fmt=plistlib.FMT_BINARY)
with open(os.path.join(out, "VersionInfo.plist"), "wb") as f:
    plistlib.dump({"NSManagedObjectModel_VersionHashes": {"Model": {"Parent": b"\x01" * 32, "Child": b"\x02" * 32}},
                   "NSManagedObjectModel_VersionChecksums": {"Model": "AAAA"}}, f, fmt=plistlib.FMT_BINARY)
