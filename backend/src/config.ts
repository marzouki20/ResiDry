import { z } from 'zod';

const configSchema = z.object({
  FIREBASE_PROJECT_ID: z.string().trim().min(1),
  PORT: z.coerce.number().int().min(1).max(65535).default(8080),
  INVITATION_CONTINUE_URL: z.string().url().refine((value) => value.startsWith('https://'), {
    message: 'INVITATION_CONTINUE_URL must use HTTPS.',
  }),
});

export type AppConfig = {
  firebaseProjectId: string;
  port: number;
  invitationContinueUrl: string;
};

export function loadConfig(environment: NodeJS.ProcessEnv = process.env): AppConfig {
  const parsed = configSchema.safeParse(environment);
  if (!parsed.success) {
    throw new Error(`Invalid backend configuration: ${parsed.error.message}`);
  }
  return {
    firebaseProjectId: parsed.data.FIREBASE_PROJECT_ID,
    port: parsed.data.PORT,
    invitationContinueUrl: parsed.data.INVITATION_CONTINUE_URL,
  };
}
