import { Module } from '@nestjs/common';
import { AuthenticationModule } from '@nestjs/authentication';
import { DatabaseModule } from '../database/database.module.js';
import { AuthController } from './auth.controller.js';
import { AuthService } from './auth.service.js';
import { JwtAuthProvider } from './jwt-auth.provider.js';

@Module({
  imports: [
    DatabaseModule,
    AuthenticationModule.forRootAsync({
      globalGuard: false,
      useFactory: () => {
        const key = process.env.JWT_SECRET;

        if (!key) {
          throw new Error('JWT_SECRET is required');
        }

        return {
          accessToken: {
            key,
            issuer: 'ros-platform',
            audience: 'ros-platform-api',
            ttl: '15m',
          },
          refreshToken: false,
        };
      },
    }),
  ],
  controllers: [AuthController],
  providers: [AuthService, JwtAuthProvider],
})
export class AuthModule {}
