import {
  Body,
  Controller,
  Get,
  Header,
  HttpCode,
  HttpStatus,
  Post,
  UseGuards,
} from '@nestjs/common';
import { AuthenticationGuard, CurrentUser } from '@nestjs/authentication';
import { AuthService } from './auth.service.js';
import type { AuthenticatedProfile } from './jwt-auth.provider.js';
import { loginSchema, type LoginInput } from './login.schema.js';
import { registerSchema, type RegisterInput } from './register.schema.js';

@Controller('auth')
export class AuthController {
  constructor(private readonly auth: AuthService) {}

  @Post('register')
  register(@Body({ schema: registerSchema }) input: RegisterInput) {
    return this.auth.register(input);
  }

  @Post('login')
  @HttpCode(HttpStatus.OK)
  @Header('Cache-Control', 'no-store')
  login(@Body({ schema: loginSchema }) input: LoginInput) {
    return this.auth.login(input);
  }

  @Get('me')
  @UseGuards(AuthenticationGuard)
  @Header('Cache-Control', 'no-store')
  me(@CurrentUser() user: AuthenticatedProfile) {
    return user;
  }
}
