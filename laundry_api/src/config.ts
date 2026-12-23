import { z } from 'zod';

const optional = z.preprocess(
  (value) => (typeof value === 'string' && value.trim() === '' ? undefined : value),
  z.string().trim().optional(),
);

const schema = z.object({
  PORT: z.coerce.number().int().min(1).max(65535).default(8090),
  FIREBASE_PROJECT_ID: optional,
  STRIPE_SECRET_KEY: optional.refine(
    (key) => key === undefined || /^(sk|rk)_test_/.test(key),
    'Only Stripe test keys are accepted (sk_test_ or rk_test_).',
  ),
  STRIPE_WEBHOOK_SECRET: optional.refine(
    (key) => key === undefined || key.startsWith('whsec_'),
    'Must start with whsec_.',
  ),
  LAUNDRY_TND_TO_EUR_RATE: optional.refine(
    (rate) => rate === undefined || (/^\d{1,3}(\.\d{1,6})?$/.test(rate) && Number(rate) > 0),
    'Must be a positive number such as 0.30.',
  ),
  LAUNDRY_PUBLIC_URL: optional.refine(
    (url) => url === undefined || /^https?:\/\/[^\s/]+/.test(url),
    'Must start with http:// or https://.',
  ),
  BREVO_API_KEY: optional,
  BREVO_SENDER_EMAIL: optional.refine(
    (email) => email === undefined || z.string().email().safeParse(email).success,
    'Must be an email address.',
  ),
  BREVO_SENDER_NAME: optional,
  BREVO_SMS_SENDER: optional.refine(
    (name) => name === undefined || /^[A-Za-z0-9]{1,11}$/.test(name),
    'Must be 1 to 11 letters or digits.',
  ),
});

export interface Config {
  port: number;
  projectId?: string;
  stripe?: { secretKey: string; webhookSecret?: string; rate: string; publicUrl: string };
  brevo?: { apiKey: string; senderEmail: string; senderName: string; smsSender?: string };
}

/** Never prints the value of a key, only the name of the invalid setting. */
export function loadConfig(env: NodeJS.ProcessEnv = process.env): Config {
  const result = schema.safeParse(env);
  if (!result.success) {
    const problems = result.error.issues.map((issue) => `${issue.path.join('.')}: ${issue.message}`);
    throw new Error(`Invalid configuration in .env\n${problems.join('\n')}`);
  }
  const value = result.data;
  return {
    port: value.PORT,
    projectId: value.FIREBASE_PROJECT_ID,
    stripe:
      value.STRIPE_SECRET_KEY && value.LAUNDRY_TND_TO_EUR_RATE && value.LAUNDRY_PUBLIC_URL
        ? {
            secretKey: value.STRIPE_SECRET_KEY,
            webhookSecret: value.STRIPE_WEBHOOK_SECRET,
            rate: value.LAUNDRY_TND_TO_EUR_RATE,
            publicUrl: value.LAUNDRY_PUBLIC_URL.replace(/\/+$/, ''),
          }
        : undefined,
    brevo:
      value.BREVO_API_KEY && value.BREVO_SENDER_EMAIL
        ? {
            apiKey: value.BREVO_API_KEY,
            senderEmail: value.BREVO_SENDER_EMAIL,
            senderName: value.BREVO_SENDER_NAME ?? 'ResiDry',
            smsSender: value.BREVO_SMS_SENDER,
          }
        : undefined,
  };
}
