export type InvitationEmail = {
  to: string;
  managerName?: string;
  passwordResetLink: string;
};

export interface EmailSender {
  sendInvitation(message: InvitationEmail): Promise<void>;
}

/**
 * Safe default for source-only deployments. A real provider implementation is
 * injected by the deployment environment; no credentials are kept in this repo.
 */
export class UnconfiguredEmailSender implements EmailSender {
  async sendInvitation(_: InvitationEmail): Promise<void> {
    throw new Error('No transactional email provider is configured.');
  }
}
