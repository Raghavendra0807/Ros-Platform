import { Injectable, NotFoundException } from '@nestjs/common';
import { PrismaService } from '../database/prisma.service.js';
import type { Prisma } from '../generated/prisma/client.js';
import type { CreateWorkspaceInput } from './create-workspace.schema.js';

const workspaceFields = {
  id: true,
  name: true,
  ownerId: true,
  createdAt: true,
  updatedAt: true,
} satisfies Prisma.WorkspaceSelect;

@Injectable()
export class WorkspacesService {
  constructor(private readonly prisma: PrismaService) {}

  create(ownerId: string, { name }: CreateWorkspaceInput) {
    return this.prisma.db.workspace.create({
      data: { name, ownerId },
      select: workspaceFields,
    });
  }

  list(ownerId: string) {
    return this.prisma.db.workspace.findMany({
      where: { ownerId },
      orderBy: [{ createdAt: 'desc' }, { id: 'desc' }],
      select: workspaceFields,
    });
  }

  async getById(ownerId: string, workspaceId: string) {
    const workspace = await this.prisma.db.workspace.findUnique({
      where: { id: workspaceId, ownerId },
      select: workspaceFields,
    });

    if (!workspace) {
      throw new NotFoundException('Workspace not found');
    }

    return workspace;
  }
}
