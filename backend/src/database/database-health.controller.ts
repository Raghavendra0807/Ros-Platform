import { Controller, Get, ServiceUnavailableException } from '@nestjs/common';
import { PrismaService } from './prisma.service.js';

@Controller('health')
export class DatabaseHealthController {
  constructor(private readonly prisma: PrismaService) {}

  @Get('db')
  async check() {
    try {
      await this.prisma.db.user.findFirst({ select: { id: true } });
      return { status: 'ok' };
    } catch {
      throw new ServiceUnavailableException('Database unavailable');
    }
  }
}