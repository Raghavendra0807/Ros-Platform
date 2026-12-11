import {
  ConflictException,
  Injectable,
  UnauthorizedException,
} from '@nestjs/common';
import { PasswordHasher, TokenService } from '@nestjs/authentication';
import { PrismaService } from '../database/prisma.service.js';
import { Prisma } from '../generated/prisma/client.js';
import type { LoginInput } from './login.schema.js';
import type { RegisterInput } from './register.schema.js';

@Injectable()
export class AuthService {
  constructor(
    private readonly prisma: PrismaService,
    private readonly passwordHasher: PasswordHasher,
    private readonly tokens: TokenService,
  ) {}

  async register({ email, password }: RegisterInput) {
    const passwordHash = await this.passwordHasher.hash(password);

    try {
      return await this.prisma.db.user.create({
        data: { email, passwordHash },
        select: {
          id: true,
          email: true,
          role: true,
          createdAt: true,
        },
      });
    } catch (error) {
      if (
        error instanceof Prisma.PrismaClientKnownRequestError &&
        error.code === 'P2002'
      ) {
        throw new ConflictException('Email already registered');
      }
      throw error;
    }
  }

  async login({ email, password }: LoginInput) {
    const user = await this.prisma.db.user.findUnique({
      where: { email },
      select: { id: true, passwordHash: true },
    });

    const validPassword = await this.passwordHasher.verify(
      password,
      user?.passwordHash,
    );

    if (!user || !validPassword) {
      throw new UnauthorizedException('Invalid email or password');
    }

    const { accessToken, expiresIn } = await this.tokens.issue(user.id, {
      method: 'password',
    });

    return { accessToken, tokenType: 'Bearer', expiresIn };
  }
}
