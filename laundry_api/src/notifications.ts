import { ApiError } from './errors.js';
import { buildMessage, languageOf } from './messages.js';
import type { LaundryStore } from './store.js';

export interface MessageSender {
  readonly emailEnabled: boolean;
  readonly smsEnabled: boolean;
  email(to: { email: string; name: string }, subject: string, html: string): Promise<void>;
  sms(phone: string, text: string): Promise<void>;
}

export interface BrevoSettings {
  apiKey: string;
  senderEmail: string;
  senderName: string;
  smsSender?: string;
}

export class BrevoSender implements MessageSender {
  constructor(
    private readonly settings?: BrevoSettings,
    private readonly request: typeof fetch = fetch,
  ) {}

  get emailEnabled() {
    return this.settings !== undefined;
  }
  get smsEnabled() {
    return this.settings?.smsSender !== undefined;
  }

  private async post(path: string, body: unknown) {
    const response = await this.request(`https://api.brevo.com/v3${path}`, {
      method: 'POST',
      headers: { 'api-key': this.settings!.apiKey, 'content-type': 'application/json', accept: 'application/json' },
      body: JSON.stringify(body),
      signal: AbortSignal.timeout(15_000),
    });
    if (!response.ok) throw new Error(`Brevo refused the message (HTTP ${response.status})`);
  }

  email(to: { email: string; name: string }, subject: string, html: string) {
    const { senderEmail, senderName } = this.settings!;
    return this.post('/smtp/email', {
      sender: { email: senderEmail, name: senderName },
      to: [to.name ? to : { email: to.email }],
      subject,
      htmlContent: html,
    });
  }

  sms(phone: string, text: string) {
    return this.post('/transactionalSMS/send', {
      sender: this.settings!.smsSender,
      recipient: phone.replace('+', ''),
      content: text,
      type: 'transactional',
      unicodeEnabled: true,
    });
  }
}

export class NotificationService {
  constructor(
    private readonly store: LaundryStore,
    private readonly sender: MessageSender,
    private readonly emailOf: (uid: string) => Promise<string | null>,
    private readonly log: (message: string) => void = () => {},
  ) {}

  /** Each message is attempted once: a missing email is better than ten. */
  async notify(uid: string, eventId: string): Promise<{ sent: string[] }> {
    const event = await this.store.event(eventId);
    // Only the person who made the change may announce it.
    if (!event || event.actorId !== uid) throw new ApiError(404, 'event_not_found');
    if (event.residentId === uid) return { sent: [] };

    const profile = await this.store.profile(event.residentId);
    const message = buildMessage(
      event.type,
      event.newStatus,
      languageOf(profile.language),
      profile.name,
      event.laundryId,
    );
    if (!message) return { sent: [] };

    const sent: string[] = [];
    const attempt = async (channel: 'email' | 'sms', send: () => Promise<void>) => {
      const id = `${eventId}_${channel}`;
      const claimed = await this.store.claimNotification(id, {
        event_id: eventId,
        channel,
        resident_id: event.residentId,
      });
      if (!claimed) return;
      try {
        await send();
      } catch (error) {
        this.log(`${id}: ${error instanceof Error ? error.message : 'failed'}`);
        await this.store.finishNotification(id, 'failed');
        return;
      }
      await this.store.finishNotification(id, 'sent');
      sent.push(channel);
    };

    if (this.sender.emailEnabled && profile.email) {
      const email = await this.emailOf(event.residentId);
      if (email) {
        await attempt('email', () => this.sender.email({ email, name: profile.name }, message.subject, message.html));
      }
    }
    if (this.sender.smsEnabled && profile.sms && /^\+216[234579]\d{7}$/.test(profile.phone)) {
      await attempt('sms', () => this.sender.sms(profile.phone, message.sms));
    }
    return { sent };
  }
}
