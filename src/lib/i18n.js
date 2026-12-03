// Three-way string picker shared by every view.
// Arguments are ordered (pt, en, zh); the app defaults to Chinese.
export function pick(lang, pt, en, zh) {
  if (lang === 'pt') return pt
  if (lang === 'zh') return zh
  return en
}

export const LANG_ORDER = ['zh', 'en', 'pt']
