import { createAssistantHandler } from './handler.mjs';

Deno.serve(createAssistantHandler({ env: Deno.env.toObject() }));
