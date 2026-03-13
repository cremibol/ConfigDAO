# ConfigDAO

**Version:** 1.0.0

ConfigDAO is a Clarity smart contract for decentralized, on-chain parameter tuning. It enables DAOs to govern protocol configuration values such as fee tiers, collateral ratios, and other numeric settings through a structured proposal-and-vote workflow. Members propose parameter changes, vote during a defined window, and execute approved changes -- all on-chain with full transparency.

---

## Table of Contents

- [Features](#features)
- [Architecture Overview](#architecture-overview)
- [Error Codes](#error-codes)
- [Contract Functions](#contract-functions)
  - [Admin Functions](#admin-functions)
  - [Parameter Management](#parameter-management)
  - [Proposal Functions](#proposal-functions)
  - [Read-Only Functions](#read-only-functions)
- [Installation](#installation)
- [Testing](#testing)
- [Deployment](#deployment)
- [Usage Examples](#usage-examples)
- [Security Considerations](#security-considerations)
- [License](#license)

---

## Features

- **Role-Based Access Control** -- Separate admin and member roles with the contract deployer as the permanent super-admin.
- **Bounded Parameters** -- Every protocol parameter is registered with explicit min/max bounds, preventing out-of-range values from ever being proposed or applied.
- **Proposal Lifecycle** -- A complete lifecycle of create, vote, finalize, and execute ensures structured governance.
- **Configurable Quorum** -- The quorum threshold (default 51%) can be adjusted by admins to fit the needs of the DAO.
- **Time-Locked Voting** -- Each proposal has a fixed voting window of 144 blocks (~24 hours), enforced at the protocol level.
- **One-Member-One-Vote** -- Duplicate voting on a single proposal is prevented by on-chain tracking.

---

## Architecture Overview

```
Admins                     Members
  |                           |
  |-- add/remove members      |-- create proposals
  |-- register parameters     |-- vote on proposals
  |-- update param bounds     |-- finalize proposals
  |-- set quorum              |-- execute approved proposals
  |                           |
  v                           v
+-------------------------------------------------+
|              ConfigDAO Contract                  |
|                                                  |
|  [Parameters Map]    [Proposals Map]   [Votes]   |
|  param-name ->       proposal-id ->    (id,      |
|    value, min,         proposer,        voter) -> |
|    max, desc           param, value,    in-favor  |
|                        status, votes,             |
|                        blocks, desc               |
+-------------------------------------------------+
```

**Proposal Status Flow:**

```
ACTIVE (u0) --> APPROVED (u1) --> EXECUTED (u3)
            \-> REJECTED (u2)
```

---

## Error Codes

| Code | Constant | Description |
|------|----------|-------------|
| u1000 | `ERR_UNAUTHORIZED` | Caller lacks required admin or member privileges |
| u1001 | `ERR_ALREADY_MEMBER` | The principal is already a DAO member |
| u1002 | `ERR_NOT_MEMBER` | The principal is not a DAO member |
| u1003 | `ERR_PROPOSAL_NOT_FOUND` | No proposal exists with the given ID |
| u1004 | `ERR_ALREADY_VOTED` | The member has already voted on this proposal |
| u1005 | `ERR_VOTING_CLOSED` | The voting period has ended or proposal is no longer active |
| u1006 | `ERR_VOTING_STILL_ACTIVE` | Cannot finalize -- the voting period has not ended yet |
| u1007 | `ERR_PROPOSAL_ALREADY_EXECUTED` | The proposal has already been finalized or executed |
| u1008 | `ERR_PROPOSAL_NOT_APPROVED` | Cannot execute -- the proposal was not approved |
| u1009 | `ERR_INVALID_PARAMETER` | The parameter name or configuration is invalid |
| u1010 | `ERR_PARAM_NOT_FOUND` | No parameter exists with the given name |
| u1011 | `ERR_VALUE_OUT_OF_RANGE` | The value falls outside the allowed min/max bounds |
| u1012 | `ERR_ALREADY_EXECUTED` | The proposal has already been executed |

---

## Contract Functions

### Admin Functions

#### `add-admin`

```clarity
(define-public (add-admin (new-admin principal)) -> (response bool uint))
```

Grants admin privileges to a new principal. Only callable by existing admins.

| Parameter | Type | Description |
|-----------|------|-------------|
| `new-admin` | `principal` | The address to grant admin rights to |

---

#### `remove-admin`

```clarity
(define-public (remove-admin (admin principal)) -> (response bool uint))
```

Revokes admin privileges from a principal. Only callable by the contract owner (deployer). The contract owner cannot be removed.

| Parameter | Type | Description |
|-----------|------|-------------|
| `admin` | `principal` | The address to revoke admin rights from |

---

#### `add-member`

```clarity
(define-public (add-member (new-member principal)) -> (response bool uint))
```

Adds a new member to the DAO. Increments the total member count. Only callable by admins.

| Parameter | Type | Description |
|-----------|------|-------------|
| `new-member` | `principal` | The address to add as a DAO member |

---

#### `remove-member`

```clarity
(define-public (remove-member (member principal)) -> (response bool uint))
```

Removes an existing member from the DAO. Decrements the total member count. Only callable by admins.

| Parameter | Type | Description |
|-----------|------|-------------|
| `member` | `principal` | The address to remove from DAO membership |

---

### Parameter Management

#### `register-parameter`

```clarity
(define-public (register-parameter
    (param-name (string-ascii 64))
    (initial-value uint)
    (min-value uint)
    (max-value uint)
    (description (string-ascii 128))
) -> (response bool uint))
```

Registers a new protocol parameter with an initial value and enforced bounds. Only callable by admins. The initial value must fall within the specified min/max range.

| Parameter | Type | Description |
|-----------|------|-------------|
| `param-name` | `string-ascii 64` | Unique identifier for the parameter |
| `initial-value` | `uint` | Starting value for the parameter |
| `min-value` | `uint` | Minimum allowed value (inclusive) |
| `max-value` | `uint` | Maximum allowed value (inclusive) |
| `description` | `string-ascii 128` | Human-readable description of the parameter |

---

#### `update-parameter-bounds`

```clarity
(define-public (update-parameter-bounds
    (param-name (string-ascii 64))
    (new-min uint)
    (new-max uint)
) -> (response bool uint))
```

Updates the min/max bounds of an existing parameter. Only callable by admins. The new minimum must be less than or equal to the new maximum.

| Parameter | Type | Description |
|-----------|------|-------------|
| `param-name` | `string-ascii 64` | Name of the parameter to update |
| `new-min` | `uint` | New minimum allowed value |
| `new-max` | `uint` | New maximum allowed value |

---

#### `set-quorum-threshold`

```clarity
(define-public (set-quorum-threshold (new-threshold uint)) -> (response bool uint))
```

Sets the quorum percentage required for proposal approval. Must be between 1 and 100 (inclusive). Only callable by admins.

| Parameter | Type | Description |
|-----------|------|-------------|
| `new-threshold` | `uint` | New quorum percentage (1-100) |

---

### Proposal Functions

#### `create-proposal`

```clarity
(define-public (create-proposal
    (param-name (string-ascii 64))
    (new-value uint)
    (description (string-ascii 256))
) -> (response uint uint))
```

Creates a new proposal to change a registered parameter's value. The proposed value must fall within the parameter's allowed bounds. Only callable by DAO members. Returns the new proposal ID on success.

The voting window begins at the current block height and ends after `VOTING_PERIOD` (144 blocks, approximately 24 hours).

| Parameter | Type | Description |
|-----------|------|-------------|
| `param-name` | `string-ascii 64` | Name of the parameter to change |
| `new-value` | `uint` | Proposed new value |
| `description` | `string-ascii 256` | Explanation of the proposed change |

---

#### `vote`

```clarity
(define-public (vote (proposal-id uint) (in-favor bool)) -> (response bool uint))
```

Casts a vote on an active proposal. Each member may vote once per proposal. The proposal must be in `ACTIVE` status and the voting period must not have elapsed.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the proposal to vote on |
| `in-favor` | `bool` | `true` to vote for, `false` to vote against |

---

#### `finalize-proposal`

```clarity
(define-public (finalize-proposal (proposal-id uint)) -> (response uint uint))
```

Finalizes a proposal after its voting period has ended. The proposal is approved if both conditions are met:

1. **Quorum** -- Total votes cast as a percentage of total members meets or exceeds the quorum threshold.
2. **Majority** -- Votes in favor strictly exceed votes against.

If approved, the status is set to `APPROVED` (u1). Otherwise, it is set to `REJECTED` (u2). This function can be called by anyone.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the proposal to finalize |

---

#### `execute-proposal`

```clarity
(define-public (execute-proposal (proposal-id uint)) -> (response bool uint))
```

Executes an approved proposal by applying the parameter change on-chain. The proposal must be in `APPROVED` status. After execution, the proposal status is set to `EXECUTED` (u3). This function can be called by anyone.

| Parameter | Type | Description |
|-----------|------|-------------|
| `proposal-id` | `uint` | ID of the approved proposal to execute |

---

### Read-Only Functions

#### `get-parameter`

```clarity
(define-read-only (get-parameter (param-name (string-ascii 64)))
  -> (optional { value: uint, min-value: uint, max-value: uint, description: (string-ascii 128) }))
```

Returns the full configuration of a registered parameter, including its current value, bounds, and description. Returns `none` if the parameter does not exist.

---

#### `get-parameter-value`

```clarity
(define-read-only (get-parameter-value (param-name (string-ascii 64))) -> (response uint uint))
```

Returns only the current value of a registered parameter. Returns `ERR_PARAM_NOT_FOUND` if the parameter does not exist.

---

#### `get-proposal`

```clarity
(define-read-only (get-proposal (proposal-id uint))
  -> (optional { proposer: principal, param-name: (string-ascii 64), new-value: uint,
       status: uint, votes-for: uint, votes-against: uint, start-block: uint,
       end-block: uint, description: (string-ascii 256) }))
```

Returns the full details of a proposal. Returns `none` if the proposal does not exist.

---

#### `get-vote`

```clarity
(define-read-only (get-vote (proposal-id uint) (voter principal))
  -> (optional { in-favor: bool }))
```

Returns the vote record for a specific voter on a specific proposal. Returns `none` if the voter has not voted on the proposal.

---

#### `get-is-member`

```clarity
(define-read-only (get-is-member (account principal)) -> bool)
```

Returns `true` if the given account is a DAO member.

---

#### `get-is-admin`

```clarity
(define-read-only (get-is-admin (account principal)) -> bool)
```

Returns `true` if the given account is an admin or the contract owner.

---

#### `get-member-count`

```clarity
(define-read-only (get-member-count) -> uint)
```

Returns the total number of current DAO members.

---

#### `get-proposal-count`

```clarity
(define-read-only (get-proposal-count) -> uint)
```

Returns the total number of proposals created (including finalized and executed ones).

---

#### `get-quorum-threshold`

```clarity
(define-read-only (get-quorum-threshold) -> uint)
```

Returns the current quorum threshold percentage (1-100).

---

## Installation

### Prerequisites

- [Clarinet](https://github.com/hirosystems/clarinet) (v2.0 or later)
- [Node.js](https://nodejs.org/) (v18 or later, for testing utilities)

### Setup

1. **Install Clarinet:**

```bash
# macOS / Linux
brew install hirosystems/tap/clarinet

# Or via cargo
cargo install clarinet-cli
```

2. **Create a new Clarinet project (or use an existing one):**

```bash
clarinet new config-dao
cd config-dao
```

3. **Add the contract:**

```bash
clarinet contract new config-dao
```

4. **Replace the generated contract file** at `contracts/config-dao.clar` with the ConfigDAO contract source code.

5. **Verify the setup:**

```bash
clarinet check
```

This command validates the Clarity syntax and ensures the contract compiles without errors.

---

## Testing

### Using the Clarinet Console

Launch an interactive REPL session to manually test contract functions:

```bash
clarinet console
```

Example session:

```clarity
;; Register a parameter
(contract-call? .config-dao register-parameter "swap-fee" u30 u1 u500 "Swap fee in basis points")

;; Add a member
(contract-call? .config-dao add-member 'ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5)

;; Switch sender context and create a proposal
::set_tx_sender ST1SJ3DTE5DN7X54YDH5D64R3BCB6A2AG2ZQ8YPD5
(contract-call? .config-dao create-proposal "swap-fee" u50 "Increase swap fee to 50 bps")

;; Vote on the proposal
(contract-call? .config-dao vote u0 true)

;; Advance the chain past the voting period
::advance_chain_tip 145

;; Finalize and execute
(contract-call? .config-dao finalize-proposal u0)
(contract-call? .config-dao execute-proposal u0)

;; Verify the parameter was updated
(contract-call? .config-dao get-parameter-value "swap-fee")
;; Returns: (ok u50)
```

### Writing Unit Tests

Create a test file at `tests/config-dao.test.ts`:

```typescript
import { describe, it, expect } from "vitest";
import { Cl } from "@stacks/transactions";

describe("ConfigDAO", () => {
  it("allows admin to register a parameter", () => {
    const response = simnet.callPublicFn(
      "config-dao",
      "register-parameter",
      [
        Cl.stringAscii("collateral-ratio"),
        Cl.uint(150),
        Cl.uint(100),
        Cl.uint(300),
        Cl.stringAscii("Collateral ratio percentage"),
      ],
      simnet.deployer
    );
    expect(response.result).toBeOk(Cl.bool(true));
  });

  it("prevents non-members from creating proposals", () => {
    const nonMember = simnet.getAccounts().get("wallet_1")!;
    const response = simnet.callPublicFn(
      "config-dao",
      "create-proposal",
      [
        Cl.stringAscii("collateral-ratio"),
        Cl.uint(200),
        Cl.stringAscii("Increase collateral ratio"),
      ],
      nonMember
    );
    expect(response.result).toBeErr(Cl.uint(1002));
  });
});
```

Run the tests:

```bash
clarinet test
```

---

## Deployment

### Testnet Deployment

1. **Configure your deployment plan** in `deployments/default.devnet-plan.yaml` or generate a testnet plan:

```bash
clarinet deployments generate --testnet
```

2. **Set your deployer wallet** in `settings/Testnet.toml`:

```toml
[accounts.deployer]
mnemonic = "<your-testnet-mnemonic>"
```

3. **Deploy to testnet:**

```bash
clarinet deployments apply --testnet
```

4. **Verify the deployment** using the [Stacks Explorer](https://explorer.stacks.co/?chain=testnet).

### Mainnet Deployment

1. **Generate a mainnet deployment plan:**

```bash
clarinet deployments generate --mainnet
```

2. **Configure your mainnet wallet** in `settings/Mainnet.toml` with your funded deployer mnemonic.

3. **Review the deployment plan** carefully, then apply:

```bash
clarinet deployments apply --mainnet
```

### Post-Deployment Setup

After deploying the contract, the deployer (contract owner) should perform initial setup:

1. **Register protocol parameters** -- Define all configurable parameters with appropriate bounds.
2. **Add admins** -- Grant admin rights to trusted multisig or operational wallets.
3. **Add initial members** -- Onboard the founding DAO members who will participate in governance.
4. **Set quorum threshold** -- Adjust the default 51% quorum if a different threshold is desired.

---

## Usage Examples

### Registering Common DeFi Parameters

```clarity
;; Fee tier: 0-500 basis points, starting at 30 bps (0.30%)
(contract-call? .config-dao register-parameter "swap-fee" u30 u0 u500 "DEX swap fee in basis points")

;; Collateral ratio: 100-300%, starting at 150%
(contract-call? .config-dao register-parameter "collateral-ratio" u150 u100 u300 "Minimum collateral ratio pct")

;; Liquidation penalty: 0-20%, starting at 10%
(contract-call? .config-dao register-parameter "liquidation-penalty" u10 u0 u20 "Liquidation penalty pct")
```

### Full Governance Workflow

```
1. Admin registers parameter    --> register-parameter(...)
2. Admin adds DAO members       --> add-member(...)
3. Member creates proposal      --> create-proposal(...) -> proposal-id
4. Members vote                 --> vote(proposal-id, true/false)
5. Voting period ends           --> wait 144 blocks
6. Anyone finalizes             --> finalize-proposal(proposal-id)
7. Anyone executes if approved  --> execute-proposal(proposal-id)
8. Parameter value is updated   --> get-parameter-value(...) returns new value
```

---

## Security Considerations

- **Owner Privilege** -- The contract deployer (`CONTRACT_OWNER`) has permanent super-admin status and is the only principal that can remove other admins. Ensure this address is adequately secured or is a multisig.
- **Bound Enforcement** -- Parameter bounds are enforced at proposal creation time. If an admin updates bounds after a proposal is created but before it is executed, the proposal can still execute with the originally proposed value. Admins should review pending proposals before tightening bounds.
- **Quorum Calculation** -- The quorum formula uses `(total-votes * 100) >= (total-members * quorum-threshold)`. If members are added or removed during an active voting period, the quorum check at finalization uses the member count at finalization time, not at proposal creation time.
- **No Vote Delegation** -- The contract does not support vote delegation or weighted voting. Each member has exactly one vote per proposal.
- **Permissionless Finalization and Execution** -- Both `finalize-proposal` and `execute-proposal` can be called by any address, not just members or admins. This is by design to prevent governance stalling.

---

## License

This project is open source. Specify your license in the project root.