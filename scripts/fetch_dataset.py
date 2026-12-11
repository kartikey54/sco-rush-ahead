#!/usr/bin/env python3
"""Download the CrunchCo contest CSVs (sc-developer-contest-setup, pinned commit) into
.cache/dataset for the plain-Python tests and scripts/make_dataset.py. The IRIS installer
does the same download by itself (RushAhead.Setup.Loader.Download)."""
import os
import urllib.request

BASE = "https://raw.githubusercontent.com/isc-chlangle/sc-developer-contest-setup/90f15b90705043aab2cd79092db925acc3604a62/dataset/"
FILES = ("locations.csv carriers.csv suppliers.csv customers.csv products.csv BOM.csv demandPlan.csv inventoryThresholds.csv "
         "productInventory.csv purchaseOrders.csv purchaseOrderLines.csv salesOrders.csv salesOrderLines.csv supplyShipments.csv "
         "supplyShipmentLines.csv salesShipments.csv salesShipmentLines.csv").split()
OUT = os.path.join(os.path.dirname(os.path.dirname(os.path.abspath(__file__))), ".cache", "dataset")

os.makedirs(OUT, exist_ok=True)
for f in FILES:
    p = os.path.join(OUT, f)
    if not os.path.exists(p):
        urllib.request.urlretrieve(BASE + f, p)
print("dataset in", OUT)
