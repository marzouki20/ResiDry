import Fastify, { type FastifyInstance, type FastifyRequest } from 'fastify';
import Stripe from 'stripe';

import { ApiError } from './errors.js';
import type { MessageSender, NotificationService } from './notifications.js';
import type { PaymentService } from './payments.js';

export interface AppDependencies {
  /** Returns the uid of a valid Firebase ID token and throws otherwise. */
  verifyToken: (token: string) => Promise<string>;
  payments: PaymentService;
  notifications: NotificationService;
  sender: MessageSender;
  logger?: boolean;
}

const RETURN_PAGE = `<!doctype html><html lang="en"><head><meta charset="utf-8"><meta name="viewport" content="width=device-width"><title>ResiDry</title></head>
<body style="font-family:Arial,sans-serif;text-align:center;padding:64px 24px;color:#10243e">
<h1>ResiDry</h1><p>You can return to the application and tap "I have paid".</p>
<p>Vous pouvez revenir à l’application et appuyer sur « J’ai payé ».</p>
<p dir="rtl">يمكنك العودة إلى التطبيق والضغط على «لقد دفعت».</p></body></html>`;

export function buildApp(deps: AppDependencies): FastifyInstance {
  const app = Fastify({ logger: deps.logger ?? false, bodyLimit: 1_048_576 });

  app.setErrorHandler((error, request, reply) => {
    if (error instanceof ApiError) return reply.code(error.status).send({ error: error.code });
    if (error instanceof Stripe.errors.StripeError) {
      request.log.error({ type: error.type, code: error.code }, 'Stripe error');
      return reply.code(502).send({ error: 'stripe_error' });
    }
    const status = (error as { statusCode?: number }).statusCode;
    if (status && status < 500) return reply.code(status).send({ error: 'invalid_request' });
    request.log.error(error);
    return reply.code(500).send({ error: 'server_error' });
  });

  const caller = async (request: FastifyRequest): Promise<string> => {
    const token = /^Bearer (\S+)$/.exec(request.headers.authorization ?? '')?.[1];
    if (!token) throw new ApiError(401, 'sign_in_required');
    try {
      return await deps.verifyToken(token);
    } catch {
      throw new ApiError(401, 'sign_in_required');
    }
  };
  const idOf = (request: FastifyRequest): string => {
    const { id } = request.params as { id: string };
    if (!/^[^/]{1,200}$/.test(id) || /^\.{1,2}$|^__.*__$/.test(id)) throw new ApiError(400, 'invalid_request');
    return id;
  };

  app.get('/health', async () => ({ status: 'ok' }));

  app.register(
    async (api) => {
      api.get('/capabilities', async () => ({
        payments: deps.payments.enabled,
        email: deps.sender.emailEnabled,
        sms: deps.sender.smsEnabled,
      }));
      api.get('/requests/:id/quote', async (request) =>
        deps.payments.quote(await caller(request), idOf(request)));
      api.post('/requests/:id/checkout', async (request) =>
        deps.payments.checkout(await caller(request), idOf(request)));
      api.post('/requests/:id/payment/refresh', async (request) =>
        deps.payments.refresh(await caller(request), idOf(request)));
      api.post('/events/:id/notify', async (request) =>
        deps.notifications.notify(await caller(request), idOf(request)));
      api.get('/stripe/return', async (_, reply) => reply.type('text/html; charset=utf-8').send(RETURN_PAGE));

      // Stripe signs the exact bytes, so this route must not parse the JSON.
      api.register(async (raw) => {
        raw.removeAllContentTypeParsers();
        raw.addContentTypeParser('*', { parseAs: 'buffer' }, (_, body, done) => done(null, body));
        raw.post('/stripe/webhook', async (request) => {
          const signature = request.headers['stripe-signature'];
          await deps.payments.webhook(
            Buffer.isBuffer(request.body) ? request.body : Buffer.alloc(0),
            typeof signature === 'string' ? signature : undefined,
          );
          return { received: true };
        });
      });
    },
    { prefix: '/api/laundry' },
  );
  return app;
}
