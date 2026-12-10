import {
  Body,
  Controller,
  ForbiddenException,
  Get,
  Header,
  Param,
  Post,
  UseGuards,
} from '@nestjs/common';
import { AuthenticationGuard, CurrentUser } from '@nestjs/authentication';
import { z } from 'zod';
import type { AuthenticatedProfile } from '../auth/jwt-auth.provider.js';
import {
  createWorkspaceSchema,
  type CreateWorkspaceInput,
} from './create-workspace.schema.js';
import { WorkspacesService } from './workspaces.service.js';

const workspaceIdSchema = z.uuid();

@Controller('workspaces')
@UseGuards(AuthenticationGuard)
export class WorkspacesController {
  constructor(private readonly workspaces: WorkspacesService) {}

  @Post()
  create(
    @CurrentUser() user: AuthenticatedProfile,
    @Body({ schema: createWorkspaceSchema }) input: CreateWorkspaceInput,
  ) {
    return this.workspaces.create(this.studentId(user), input);
  }

  @Get()
  @Header('Cache-Control', 'no-store')
  list(@CurrentUser() user: AuthenticatedProfile) {
    return this.workspaces.list(this.studentId(user));
  }

  @Get(':id')
  @Header('Cache-Control', 'no-store')
  getById(
    @CurrentUser() user: AuthenticatedProfile,
    @Param('id', { schema: workspaceIdSchema }) workspaceId: string,
  ) {
    return this.workspaces.getById(this.studentId(user), workspaceId);
  }

  private studentId(user: AuthenticatedProfile): string {
    if (user.role !== 'STUDENT') {
      throw new ForbiddenException('This route is for student accounts');
    }

    return user.id;
  }
}
