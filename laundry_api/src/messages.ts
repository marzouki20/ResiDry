export type Language = 'en' | 'fr' | 'ar';

type Texts = Record<Language, string>;

const statuses: Record<string, Texts> = {
  'laundry_status:deposited': {
    en: 'Your laundry has been registered.',
    fr: 'Votre linge a été enregistré.',
    ar: 'تم تسجيل غسيلك.',
  },
  'laundry_status:processing': {
    en: 'Your laundry is being cleaned.',
    fr: 'Votre linge est en cours de traitement.',
    ar: 'غسيلك قيد المعالجة.',
  },
  'laundry_status:ready': {
    en: 'Your laundry is ready.',
    fr: 'Votre linge est prêt.',
    ar: 'غسيلك جاهز.',
  },
  'laundry_status:delivered': {
    en: 'Your laundry has been delivered.',
    fr: 'Votre linge a été livré.',
    ar: 'تم تسليم غسيلك.',
  },
  'complaint_status:reviewing': {
    en: 'Your complaint is being reviewed.',
    fr: 'Votre réclamation est en cours d’examen.',
    ar: 'شكواك قيد المراجعة.',
  },
  'complaint_status:resolved': {
    en: 'Your complaint has been resolved. Open ResiDry to read the decision.',
    fr: 'Votre réclamation a été résolue. Ouvrez ResiDry pour lire la décision.',
    ar: 'تم حل شكواك. افتح ResiDry لقراءة القرار.',
  },
  'complaint_status:rejected': {
    en: 'Your complaint was not accepted. Open ResiDry to read the decision.',
    fr: 'Votre réclamation n’a pas été acceptée. Ouvrez ResiDry pour lire la décision.',
    ar: 'لم يتم قبول شكواك. افتح ResiDry لقراءة القرار.',
  },
};

const words = {
  hello: { en: 'Hello', fr: 'Bonjour', ar: 'مرحبًا' },
  request: { en: 'Request', fr: 'Demande', ar: 'الطلب' },
};

export const languageOf = (value: string): Language => (value === 'fr' || value === 'ar' ? value : 'en');

const escapeHtml = (value: string) =>
  value.replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);

export interface Message {
  subject: string;
  html: string;
  sms: string;
}

export function buildMessage(
  type: string,
  status: string,
  language: Language,
  name: string,
  laundryId: string,
): Message | null {
  const text = statuses[`${type}:${status}`]?.[language];
  if (!text) return null;
  const direction = language === 'ar' ? 'rtl' : 'ltr';
  return {
    subject: `ResiDry: ${text}`,
    sms: `ResiDry: ${text}`,
    html: `<!doctype html><html lang="${language}" dir="${direction}"><body style="margin:0;padding:32px;background:#f3f6fa;font-family:Arial,sans-serif;color:#10243e">
<div style="max-width:520px;margin:auto;padding:32px;background:#fff;border-radius:16px">
<h1 style="margin:0 0 20px;font-size:22px">ResiDry</h1>
<p>${words.hello[language]} ${escapeHtml(name)},</p>
<p style="font-size:18px"><strong>${text}</strong></p>
<p style="color:#5d6b7c">${words.request[language]}: ${escapeHtml(laundryId)}</p>
</div></body></html>`,
  };
}
