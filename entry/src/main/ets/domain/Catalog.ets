// Generated from knowledge/catalog.json by scripts/sync_catalog.py.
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
export const CATALOG_VERSION: string = "2026-12-02";
export const REGIONS: RegionOption[] = [
  {
    "id": "auto",
    "title": "不指定"
  },
  {
    "id": "us",
    "title": "美国"
  },
  {
    "id": "jp",
    "title": "日本"
  },
  {
    "id": "au",
    "title": "澳大利亚"
  }
];
export const CUES: CulturalCue[] = [
  {
    "id": "us_ped_xing",
    "context": "us",
    "allowAuto": true,
    "tokens": [
      "PED XING"
    ],
    "supportTokens": [],
    "visualCue": "",
    "sentence": "路上的 PED XING 是在提醒开车的人留意过马路的行人。",
    "source": "https://www.fdot.gov/docs/default-source/traffic/trafficservices/Studies/TEM/TEM2017/TEM-Chapter-4-June-2018.pdf#page=5",
    "scope": "美国道路文字示例，只有可见道路语境才作为云端证据；单独的候选词不提供过街行动建议。"
  },
  {
    "id": "jp_otoshi",
    "context": "jp",
    "allowAuto": true,
    "tokens": [
      "お通し",
      "御通し",
      "OTOSHI"
    ],
    "supportTokens": [],
    "visualCue": "",
    "sentence": "在日本一些居酒屋，先端来的这份小菜叫お通し，有时算在座位费里。",
    "source": "https://www.japan.travel/en/guide/night-life/",
    "scope": "只解释部分日本居酒屋，费用和做法随店而异。"
  },
  {
    "id": "au_barbie",
    "context": "au",
    "allowAuto": false,
    "tokens": [
      "BARBIE"
    ],
    "supportTokens": [
      "BBQ",
      "BARBECUE",
      "GRILL"
    ],
    "visualCue": "",
    "sentence": "这里的 Barbie 说的是用烤架做饭的烧烤聚会。",
    "source": "https://www.dfat.gov.au/sites/default/files/on-track-pre-departure-guidebook.pdf#page=22",
    "scope": "需要澳大利亚场景以及可见烧烤线索；排除玩偶、电影和品牌。"
  },
  {
    "id": "au_bring_a_plate",
    "context": "au",
    "allowAuto": false,
    "tokens": [
      "BRING A PLATE"
    ],
    "supportTokens": [],
    "visualCue": "",
    "sentence": "在澳大利亚的一些聚会里，Bring a plate 的意思是带一份食物来和大家分享。",
    "source": "https://www.dfat.gov.au/sites/default/files/on-track-pre-departure-guidebook.pdf#page=22",
    "scope": "需要澳大利亚聚会语境；包装、食谱和私人信息不作文化解释。"
  },
  {
    "id": "jp_temizu",
    "context": "jp",
    "allowAuto": false,
    "tokens": [],
    "supportTokens": [],
    "visualCue": "basin_and_ladle_at_shrine",
    "sentence": "在日本一些神社，人们会在这里用水洗手，再继续往里走。",
    "source": "https://faq.japan-travel.jnto.go.jp/en/guide/shrine-and-temple-traditions/",
    "scope": "日本上下文明确且同一区域可见净手石盆和长柄水勺；普通水景不适用。"
  }
];
