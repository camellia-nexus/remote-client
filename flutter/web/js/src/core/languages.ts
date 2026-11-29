import catalogs from './languages.generated.json' with { type: 'json' };

export const clientLanguages = [
  ['en', 'English'],
  ['cn', '简体中文'],
  ['tw', '繁體中文']
];

export function translateClientText(text: string, locale: string): string {
  const normalized = locale.trim().toLowerCase().replace(/_/g, '-');
  const parts = normalized.split('-');
  const traditional = parts.includes('hant') ||
    (!parts.includes('hans') && parts.some((part) => ['tw', 'hk', 'mo'].includes(part)));
  const language = normalized === 'tw' || (parts[0] === 'zh' && traditional)
    ? 'tw'
    : normalized === 'cn' || parts[0] === 'zh' ? 'cn' : 'en';
  const selected: Record<string, string> = catalogs[language];
  const english: Record<string, string> = catalogs.en;
  return selected[text] || english[text] || text;
}
