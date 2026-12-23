import { buildEmail } from './email.js';

export type Language = 'en' | 'fr' | 'ar';

type Texts = Record<Language, string>;

export const statuses: Record<string, Texts> = {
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

export const languageOf = (value: string): Language => (value === 'fr' || value === 'ar' ? value : 'en');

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
  return {
    subject: `ResiDry: ${text}`,
    sms: `ResiDry: ${text}`,
    html: buildEmail({ type, status, language, name, laundryId, text }),
  };
}
