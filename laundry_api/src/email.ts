import type { Language } from './messages.js';

type Texts = Record<Language, string>;

const words = {
  brand: { en: 'Laundry', fr: 'Linge', ar: 'الغسيل' },
  hello: { en: 'Hello', fr: 'Bonjour', ar: 'مرحبًا' },
  request: { en: 'Request', fr: 'Demande', ar: 'الطلب' },
  next: { en: 'What happens next', fr: 'Et ensuite ?', ar: 'الخطوة التالية' },
  footer: {
    en: 'You receive this email because laundry emails are turned on in ResiDry. You can turn them off in the Laundry notification settings.',
    fr: 'Vous recevez cet email car les emails du linge sont activés dans ResiDry. Vous pouvez les désactiver dans les réglages de notification du linge.',
    ar: 'تصلك هذه الرسالة لأن رسائل الغسيل مفعّلة في ResiDry. يمكنك إيقافها من إعدادات إشعارات الغسيل.',
  },
} satisfies Record<string, Texts>;

const steps: { status: string; label: Texts }[] = [
  { status: 'deposited', label: { en: 'Deposited', fr: 'Déposé', ar: 'تم الإيداع' } },
  { status: 'processing', label: { en: 'Cleaning', fr: 'Traitement', ar: 'المعالجة' } },
  { status: 'ready', label: { en: 'Ready', fr: 'Prêt', ar: 'جاهز' } },
  { status: 'delivered', label: { en: 'Delivered', fr: 'Livré', ar: 'تم التسليم' } },
];

/** Accent colour, its light background, a symbol and the next step. */
const looks: Record<string, { color: string; soft: string; symbol: string; next: Texts }> = {
  'laundry_status:deposited': {
    color: '#A44832',
    soft: '#FFE6DC',
    symbol: '1',
    next: {
      en: 'The laundry company will start cleaning it. We will write to you when it does.',
      fr: 'Le pressing va commencer le traitement. Nous vous écrirons à ce moment-là.',
      ar: 'ستبدأ المغسلة بالتنظيف، وسنراسلك عند ذلك.',
    },
  },
  'laundry_status:processing': {
    color: '#684099',
    soft: '#EFE7FA',
    symbol: '2',
    next: {
      en: 'There is nothing to do for now. We will write to you when it is ready.',
      fr: 'Vous n’avez rien à faire. Nous vous écrirons dès qu’il sera prêt.',
      ar: 'لا يلزمك فعل أي شيء الآن. سنراسلك عندما يصبح جاهزًا.',
    },
  },
  'laundry_status:ready': {
    color: '#136C58',
    soft: '#E0F3E9',
    symbol: '&#10003;',
    next: {
      en: 'Open your request in ResiDry and tap “Pass”. Show the QR code to the driver at delivery.',
      fr: 'Ouvrez votre demande dans ResiDry et appuyez sur « Pass ». Montrez le QR code au livreur.',
      ar: 'افتح طلبك في ResiDry واضغط على «البطاقة»، ثم أظهر رمز QR للسائق عند التسليم.',
    },
  },
  'laundry_status:delivered': {
    color: '#126582',
    soft: '#DFF3FA',
    symbol: '&#10003;',
    next: {
      en: 'Rate the service in ResiDry. If something is wrong, use “Report an issue” on your request.',
      fr: 'Notez le service dans ResiDry. En cas de problème, signalez-le depuis votre demande.',
      ar: 'قيّم الخدمة في ResiDry. وإن وُجدت مشكلة، أبلغ عنها من صفحة طلبك.',
    },
  },
  'complaint_status:reviewing': {
    color: '#684099',
    soft: '#EFE7FA',
    symbol: '&#8230;',
    next: {
      en: 'We will write to you when a decision is made.',
      fr: 'Nous vous écrirons dès qu’une décision sera prise.',
      ar: 'سنراسلك عند اتخاذ القرار.',
    },
  },
  'complaint_status:resolved': {
    color: '#136C58',
    soft: '#E0F3E9',
    symbol: '&#10003;',
    next: {
      en: 'The full answer is in ResiDry, under Laundry > Complaints.',
      fr: 'La réponse complète est dans ResiDry, rubrique Linge > Réclamations.',
      ar: 'الرد الكامل في ResiDry، ضمن الغسيل ثم الشكاوى.',
    },
  },
  'complaint_status:rejected': {
    color: '#A44832',
    soft: '#FFE6DC',
    symbol: '!',
    next: {
      en: 'The reason is in ResiDry, under Laundry > Complaints.',
      fr: 'Le motif est dans ResiDry, rubrique Linge > Réclamations.',
      ar: 'السبب موضّح في ResiDry، ضمن الغسيل ثم الشكاوى.',
    },
  },
};

const escapeHtml = (value: string) => value.replace(/[&<>"']/g, (char) => `&#${char.charCodeAt(0)};`);

function progress(status: string, language: Language, color: string): string {
  const current = steps.findIndex((step) => step.status === status);
  const cells = steps.map((step, index) => {
    const reached = index <= current;
    const weight = index === current ? 'bold' : 'normal';
    return `<td width="25%" valign="top" style="padding:0 3px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0"><tr><td height="6" bgcolor="${reached ? color : '#DDE5F6'}" style="height:6px;line-height:6px;font-size:0;border-radius:3px">&nbsp;</td></tr></table>
<p style="margin:8px 0 0;font-size:12px;line-height:16px;text-align:center;font-weight:${weight};color:${reached ? color : '#5F6F97'}">${step.label[language]}</p></td>`;
  });
  return `<tr><td style="padding:0 29px 28px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" style="table-layout:fixed"><tr>${cells.join('')}</tr></table></td></tr>`;
}

/**
 * Email clients ignore modern CSS and often block pictures, so this uses tables
 * and inline styles, and no image at all.
 */
export function buildEmail(input: {
  type: string;
  status: string;
  language: Language;
  name: string;
  laundryId: string;
  text: string;
}): string {
  const { type, status, language, text } = input;
  const { color, soft, symbol, next } = looks[`${type}:${status}`]!;
  const rtl = language === 'ar';
  const start = rtl ? 'right' : 'left';
  const name = escapeHtml(input.name.trim());
  const hello = `${words.hello[language]}${name ? ` ${name}` : ''}${rtl ? '،' : ','}`;
  return `<!doctype html>
<html lang="${language}" dir="${rtl ? 'rtl' : 'ltr'}">
<head><meta charset="utf-8"><meta name="viewport" content="width=device-width,initial-scale=1"><meta name="color-scheme" content="light"><title>ResiDry</title></head>
<body style="margin:0;padding:0;background:#F8F6F0">
<div style="display:none;max-height:0;overflow:hidden">${next[language]}</div>
<table role="presentation" dir="${rtl ? 'rtl' : 'ltr'}" width="100%" cellpadding="0" cellspacing="0" bgcolor="#F8F6F0" style="font-family:Arial,Helvetica,sans-serif;color:#1B2A4E"><tr><td align="center" style="padding:32px 12px">
<table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#FFFFFF" style="max-width:560px;border:1px solid #DDE5F6;border-radius:20px;overflow:hidden">
<tr><td bgcolor="#1E3A8A" align="${start}" style="padding:22px 32px;font-size:22px;font-weight:bold;color:#FFFFFF"><span dir="ltr">ResiDry</span><span style="font-size:14px;font-weight:normal;color:#CFE9F5">&nbsp;&nbsp;${words.brand[language]}</span></td></tr>
<tr><td align="center" bgcolor="${soft}" style="padding:36px 32px 32px">
<table role="presentation" cellpadding="0" cellspacing="0"><tr><td align="center" valign="middle" width="64" height="64" bgcolor="${color}" style="width:64px;height:64px;border-radius:32px;font-size:30px;line-height:64px;font-weight:bold;color:#FFFFFF">${symbol}</td></tr></table>
<h1 style="margin:20px 0 0;font-size:24px;line-height:32px;color:${color}">${text}</h1></td></tr>
<tr><td align="${start}" style="padding:28px 32px 24px;font-size:16px;line-height:24px">
<p style="margin:0 0 6px">${hello}</p>
<p style="margin:0;color:#5F6F97">${words.request[language]} <strong dir="ltr" style="color:#1B2A4E">#${escapeHtml(input.laundryId)}</strong></p></td></tr>
${type === 'laundry_status' ? progress(status, language, color) : ''}
<tr><td style="padding:0 32px 32px"><table role="presentation" width="100%" cellpadding="0" cellspacing="0" bgcolor="#F8F6F0" style="border-radius:14px"><tr><td align="${start}" style="padding:18px 20px;font-size:15px;line-height:23px">
<strong style="color:#1E3A8A">${words.next[language]}</strong><br>${next[language]}</td></tr></table></td></tr>
</table>
<p style="max-width:500px;margin:20px auto 0;font-size:12px;line-height:18px;text-align:center;color:#5F6F97">${words.footer[language]}</p>
</td></tr></table></body></html>`;
}
