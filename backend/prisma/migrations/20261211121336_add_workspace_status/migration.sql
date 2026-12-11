-- CreateEnum
CREATE TYPE "WorkspaceStatus" AS ENUM ('PROVISIONING', 'STARTING', 'READY', 'STOPPING', 'STOPPED', 'FAILED', 'DELETING');

-- AlterTable
ALTER TABLE "Workspace" ADD COLUMN     "status" "WorkspaceStatus" NOT NULL DEFAULT 'STOPPED';
