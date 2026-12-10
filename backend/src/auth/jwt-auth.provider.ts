import { Injectable } from '@nestjs/common';
import {
  AuthenticationRegistry,
  JwtBearerProvider,
  type JwtClaims,
} from '@nestjs/authentication';
import { PrismaService } from '../database/prisma.service.js';
import type { Prisma } from '../generated/prisma/client.js';

const profileFields = {
  id: true,
  email: true,
  role: true,
  createdAt: true,
} satisfies Prisma.UserSelect;

export type AuthenticatedProfile = Prisma.UserGetPayload<{
  select: typeof profileFields;
}>;

@Injectable()
export class JwtAuthProvider extends JwtBearerProvider<AuthenticatedProfile> {
  constructor(
    private readonly prisma: PrismaService,
    registry: AuthenticationRegistry,
  ) {
    super();
    registry.registerProvider(this);
  }

  protected validate({ sub }: JwtClaims) {
    if (!sub) {
      return null;
    }

    return this.prisma.db.user.findUnique({
      where: { id: sub },
      select: profileFields,
    });
  }
}
