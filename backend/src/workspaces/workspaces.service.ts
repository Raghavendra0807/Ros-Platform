import {
  ConflictException,
  Injectable,
  NotFoundException,
} from '@nestjs/common';
import { PrismaService } from '../database/prisma.service.js';
import type { Prisma } from '../generated/prisma/client.js';
import type { CreateWorkspaceInput } from './create-workspace.schema.js';

const workspaceFields = {
  id: true,
  name: true,
  ownerId: true,
  status: true,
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

  async start(ownerId: string, workspaceId: string) {
    // Keep the state check and update atomic so only one start can succeed.
    const [workspace] = await this.prisma.db.workspace.updateManyAndReturn({
      where: { id: workspaceId, ownerId, status: 'STOPPED' },
      data: { status: 'PROVISIONING' },
      select: workspaceFields,
    });

    if (workspace) {
      return workspace;
    }

    // Preserve the same 404 for missing workspaces and other owners.
    await this.getById(ownerId, workspaceId);
    throw new ConflictException('Only a stopped workspace can be started');
  }

  async stop(ownerId: string, workspaceId: string) {
    const [workspace] = await this.prisma.db.workspace.updateManyAndReturn({
      where: {
        id: workspaceId,
        ownerId,
        status: { in: ['PROVISIONING', 'STARTING', 'READY'] },
      },
      data: { status: 'STOPPING' },
      select: workspaceFields,
    });

    if (workspace) {
      return workspace;
    }

    await this.getById(ownerId, workspaceId);
    throw new ConflictException(
      'Workspace cannot be stopped in its current state',
    );
  }
}
