import type { WebThemeName } from './reader';

export type WebThemePreference = 'system' | WebThemeName;

export interface WebThemePreferenceOption {
  id: WebThemePreference;
  labelUr: string;
}

export const THEME_STORAGE_KEY = 'mk_web_theme_preference';

export const WEB_THEME_PREFERENCE_OPTIONS: readonly WebThemePreferenceOption[] = [
  { id: 'system', labelUr: 'سسٹم' },
  { id: 'sepia', labelUr: 'سیپیا' },
  { id: 'light', labelUr: 'روشن' },
  { id: 'dark', labelUr: 'تاریک' },
  { id: 'amoled', labelUr: 'سیاہ' },
] as const;

export function isWebThemePreference(value: unknown): value is WebThemePreference {
  return (
    value === 'system' ||
    value === 'light' ||
    value === 'sepia' ||
    value === 'dark' ||
    value === 'amoled'
  );
}

/**
 * Resolves the effective CSS `data-theme` value.
 * Owner rule: when preference is `system`, OS dark -> `dark`, OS light -> `sepia`.
 */
export function resolveEffectiveTheme(
  preference: WebThemePreference,
  systemPrefersDark: boolean,
): WebThemeName {
  if (preference === 'system') {
    return systemPrefersDark ? 'dark' : 'sepia';
  }
  return preference;
}

export function readStoredThemePreference(
  storage?: Pick<Storage, 'getItem'> | null,
): WebThemePreference {
  try {
    const raw = storage?.getItem(THEME_STORAGE_KEY);
    return isWebThemePreference(raw) ? raw : 'system';
  } catch {
    return 'system';
  }
}

export function writeStoredThemePreference(
  preference: WebThemePreference,
  storage?: Pick<Storage, 'setItem'> | null,
): void {
  try {
    storage?.setItem(THEME_STORAGE_KEY, preference);
  } catch {
    // Ignore storage errors in restricted browsing contexts.
  }
}

/**
 * Minimal blocking inline script injected into `<head>` to set `data-theme`
 * before first paint and avoid a bright white flash on reload.
 */
export const THEME_BOOT_SCRIPT = `(function(){try{var p=localStorage.getItem('${THEME_STORAGE_KEY}');if(p!=='light'&&p!=='sepia'&&p!=='dark'&&p!=='amoled'&&p!=='system'){p='system';}var d=window.matchMedia&&window.matchMedia('(prefers-color-scheme: dark)').matches;var t=p==='system'?(d?'dark':'sepia'):p;document.documentElement.setAttribute('data-theme',t);}catch(e){document.documentElement.setAttribute('data-theme','sepia');}})();`;
