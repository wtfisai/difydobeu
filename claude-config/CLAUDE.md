# CLAUDE.md

This file provides guidance to Claude Code (claude.ai/code) when working with code in this repository.

## Repository Purpose
This is the Claude Code configuration directory (~/.claude) containing user settings, agent configurations, MCP server setup, and project data.

## Key Commands

### MCP Server Management
```bash
# Check MCP server status and configuration
claude-mcp status

# Configure MCP servers
claude-mcp configure

# Restart MCP servers after configuration changes
claude-mcp restart
```

### Environment Setup
```bash
# Ensure environment variables are loaded
source .env-mcp

# Export local bin path for MCP tools
export PATH="$HOME/.local/bin:$PATH"
```

## Architecture Overview

### Directory Structure
- **agents/** - Contains 17 specialized agent markdown files for different development tasks (frontend, backend, testing, deployment, etc.)
- **projects/** - Stores project-specific conversation data and history
- **plugins/** - Plugin configuration and repositories
- **todos/** - Task tracking data for agent sessions
- **shell-snapshots/** - Captured shell session states
- **statsig/** - Analytics and telemetry data
- **ide/** - IDE integration lock files

### MCP Server Integration
The repository uses Multiple Context Protocol (MCP) servers for enhanced capabilities:
- **GitHub Integration** - Direct GitHub API access via MCP
- **Linear Project Management** - Project tracking integration
- **Notion Documentation** - Documentation management
- **Tavily Web Search** - Web search capabilities
- **Zen AI Enhancement** - Advanced AI capabilities (when configured)
- **Context7 Code Docs** - Code documentation access

### Agent System
The repository includes a comprehensive set of specialized agents that can be invoked via the Task tool:
- Each agent has specific expertise (e.g., `react-pro`, `backend-architect`, `code-reviewer`)
- Agents are defined in markdown files with tools, description, and detailed instructions
- The `agent-organizer` acts as a master orchestrator for complex multi-agent tasks

### Configuration Files
- **.env-mcp** - Environment variables for MCP servers (API keys, credentials)
- **settings.local.json** - User permissions and allowed operations
- **.credentials.json** - Stored credentials (encrypted)
- **CLAUDE.md** (this file) - Repository-specific instructions

## Important Instructions
- Always utilize specialized agents via the Task tool when appropriate for the task
- Check MCP server status before using MCP-dependent features
- Ensure environment variables are properly loaded from .env-mcp
- Use agent-organizer for complex multi-domain tasks requiring multiple specialists
- # General Development Rules

You should do task-based development. For every task, you should write the tests, implement the code, and run the tests to make sure everything works. Use `dotnet test` to run the tests or use `dotnet test --filter "FullyQualifiedName~TypeConversionTests"` to run a specific test.

When the tests pass:
* Update the todo list to reflect the task being completed
* Update the memory file to reflect the current state of the project
* Fix any warnings or errors in the code
* Commit the changes to the repository with a descriptive commit message
* Update the development guidelines to reflect anything that you've learned while working on the project
* Stop and we will open a new chat for the next task

## Retain Memory

There will be a memory file for every project.

The memory file will contain the state of the project, and any notes or relevant details you'd need to remember between chats.

Keep it up to date based on the project's current state. 

Do not annotate task completion in the memory file. It will be tracked in the to-do list.

## Update development guidelines

If necessary, update the development guidelines to reflect anything you've learned while working on the project.
- # Review guidelines

When you have finished a project:

* Run `dotnet format`
* Run the tests with `dotnet test`
* Fix all failing tests
* Fix all warnings
* Run `git diff --name-only main` to get a list of the files you've changed
* Review each of them according to the guidelines in the project memory
* Review the todo list and verify all the tasks are completed
* Review the project memory, and evaluate what should be added to the application memory
* Review the development guidelines, and evaluate what should be added to the development guidelines
- Continue working on the project in @project_folder. Follow the development guidelines in @development guidelines, and remember everything in @memory
- Always create to do list and each to do's relevant subtasks. once done check your config .js folder: /agents, /mcp, /hook, /ide etc. and map out fool list of /tools. test all for health. Next use /agent for "organizer" agent and hsr that to take and distribute all tasks as well as to do's to agents whose "expertise" is closest in likeness to the output requested item. Once agent completes thsir task ensure an intense quality check is done by the agent with this as expertise baded on the deliverable and next closestest related expert agent who must ensure standards are met before finally providing compiler expert the deliverable signed off with review and notes by these agents to identify which reviewed. if either reject the item this is kicked back to originally tasked agent with reasoning denoted by agent who denied it and the agent must uodate and resubmit before resubmit for review. if rejected 3 times then organizer agent notified and then new agent assigned with all notes / submissions / rejections with agent rejection sign off given to new agent. additionally organizer shouldnwork with ai agent to generate prompt config of new agent sho is more specialized in the topic and also machine learning agent notofied to update and hone data to better suit standards. this process also is done before final compiler sends to qa. qa notes subsequent are then taken by ML agent to adjust ML model to reglect and tailor desired response and ai agent determines whether a specialized agent is needed and how much this may save in credits. any task kr subtask that is substandard in deliverable by more than 1 agent (x3) rquires new /agent
- home/jeremyw/portainer-templates/

  � Quick Deploy

  cd ~/portainer-templates
  docker compose -f portainer-be.yml up -d
  # Access: http://localhost:9000
  # Add templates: /home/jeremyw/portainer-templates/templates.json

  All templates are production-ready with proper security, networking, health checks,
  and resource management. Run ./deploy-test.sh for validation anytime
- Ensure project directory doesnt restrict which agents are available whenever claude is started and if it is update project conrig to not restrict any functional usage of "tools". If it does then check user config and update project to reflect