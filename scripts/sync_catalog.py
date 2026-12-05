#!/usr/bin/env python3
import json
from pathlib import Path

root = Path(__file__).resolve().parents[1]
source = root / "knowledge" / "catalog.json"
target = root / "entry/src/main/ets/domain/Catalog.ets"
catalog = json.loads(source.read_text(encoding="utf-8"))
def literal(value):
    return json.dumps(value, ensure_ascii=False, indent=2)
output = """// Generated from knowledge/catalog.json by scripts/sync_catalog.py.
export interface RegionOption { id: string; title: string; }
export interface CulturalCue {
  id: string;
  context: string;
  allowAuto: boolean;
  tokens: string[];
  supportTokens: string[];
  visualCue: string;
  sentence: string;
  source: string;
  scope: string;
}
"""
output += f'export const CATALOG_VERSION: string = {literal(catalog["version"])};\n'
output += f'export const REGIONS: RegionOption[] = {literal(catalog["contexts"])};\n'
output += f'export const CUES: CulturalCue[] = {literal(catalog["cues"])};\n'
target.write_text(output, encoding="utf-8")
