import { z } from 'zod';
import { registerSchema } from './register.schema.js';

export const loginSchema = z.strictObject({
  email: registerSchema.shape.email,
  password: z.string().min(1).max(128),
});

export type LoginInput = z.infer<typeof loginSchema>;
