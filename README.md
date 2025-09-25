# Parent-Teacher DAO (PTAdao)

A decentralized autonomous organization for joint decision-making between parents and teachers in educational governance.

## Overview

PTAdao enables transparent, democratic decision-making in educational institutions by allowing both parents and teachers to participate in governance through blockchain-based voting mechanisms.

## Features

### Core Components

1. **Governance Contract** - Main contract handling DAO membership, roles, and proposal management
2. **Voting Contract** - Handles proposal voting, vote tallying, and execution

### Key Capabilities

- **Member Management**: Register parents and teachers with verified roles
- **Proposal System**: Create and manage educational governance proposals
- **Democratic Voting**: Weighted voting system considering both parent and teacher perspectives
- **Transparent Governance**: All decisions recorded on blockchain for transparency
- **Role-Based Access**: Different permissions for parents, teachers, and administrators

## Smart Contracts

- `dao-governance.clar` - Core DAO functionality and membership management
- `proposal-voting.clar` - Voting mechanisms and proposal execution

## Use Cases

- School budget allocation decisions
- Curriculum change proposals
- School policy modifications
- Event planning and approval
- Resource allocation decisions
- Teacher hiring recommendations

## Technical Stack

- **Blockchain**: Stacks blockchain
- **Smart Contract Language**: Clarity
- **Development Framework**: Clarinet
- **Testing**: Vitest

## Getting Started

```bash
# Install dependencies
npm install

# Check contracts
clarinet check

# Run tests
npm test
```

## Contributing

This project follows standard DAO governance principles with transparent decision-making processes for educational institutions.

## License

MIT License - Educational use encouraged.
