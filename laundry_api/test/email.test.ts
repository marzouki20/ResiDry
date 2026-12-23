import { describe, expect, it } from 'vitest';

import { buildMessage, statuses, type Language } from '../src/messages.js';

const languages: Language[] = ['en', 'fr', 'ar'];

describe('email design', () => {
  it('exists for every status and language, without images', () => {
    for (const key of Object.keys(statuses)) {
      const [type, status] = key.split(':') as [string, string];
      for (const language of languages) {
        const { html } = buildMessage(type, status, language, 'Lina', 'R1')!;
        expect(html).toContain(statuses[key]![language]);
        expect(html).toContain(`dir="${language === 'ar' ? 'rtl' : 'ltr'}"`);
        expect(html).not.toMatch(/undefined|<img|<script|https?:/);
      }
    }
  });

  it('escapes the name and request, and accepts an empty name', () => {
    const { html } = buildMessage('laundry_status', 'ready', 'en', '<b>Lina</b>', '"><script>')!;
    expect(html).not.toMatch(/<b>|<script/);
    expect(buildMessage('laundry_status', 'ready', 'en', '', 'R1')!.html).toContain('Hello,');
  });
});
