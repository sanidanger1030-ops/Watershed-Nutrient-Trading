# Watershed Nutrient Trading

A blockchain-based system for point–nonpoint nutrient trading with verified load reductions across a watershed.

## Overview

This project implements a comprehensive nutrient trading platform using Clarity smart contracts on the Stacks blockchain. The system enables verified nutrient reduction credit trading between point sources (like wastewater treatment plants) and nonpoint sources (like agricultural operations) within a watershed, ensuring compliance with Total Maximum Daily Load (TMDL) allocations and environmental permits.

## Problem Statement

Watersheds face significant nutrient pollution challenges from both point and nonpoint sources. Traditional command-and-control regulations can be costly and inflexible. Market-based nutrient trading offers an economically efficient alternative, allowing entities to meet water quality goals through verified nutrient reductions. However, such systems require:

- **Transparent tracking** of nutrient sources and reduction projects
- **Verified monitoring** of actual load reductions
- **Standardized equivalency** across different nutrient types and locations
- **Auditable credit management** for minting, transferring, and retiring credits
- **Compliance verification** against regulatory requirements

## System Architecture

The Watershed Nutrient Trading system consists of five interconnected smart contracts:

### 1. Facility Registry
**Purpose:** Registers and manages all participants including WWTPs, farms, and Best Management Practice (BMP) projects.

**Key Features:**
- Facility registration with baseline nutrient loads
- Permit caps and regulatory limits
- Facility type classification
- Owner management and transfer capabilities

### 2. Load Oracle
**Purpose:** Monitors and reports nutrient loads using multiple measurement methodologies.

**Key Features:**
- Flow-weighted concentration measurements
- Grab sample data recording
- Modeled load calculations
- Historical load tracking
- Data verification and timestamping

### 3. Equivalency Engine
**Purpose:** Calculates trading ratios accounting for cross-sector differences, spatial variability, and delivery factors.

**Key Features:**
- Trading ratio calculations between different nutrient types (N, P)
- Attenuation factors for transport losses
- Delivery factors for location-specific impacts
- Uncertainty buffers and safety margins
- Sector-specific multipliers

### 4. Credit Ledger
**Purpose:** Manages the lifecycle of nutrient reduction credits.

**Key Features:**
- Credit minting based on verified reductions
- Credit transfers between participants
- Credit retirement for compliance
- Balance tracking and audit trails
- Expiration management

### 5. Compliance Settlement
**Purpose:** Reconciles actual loads against permit requirements and TMDL allocations.

**Key Features:**
- Permit compliance verification
- TMDL allocation tracking
- True-up calculations
- Penalty assessment for non-compliance
- Reporting period management

## Technical Specifications

### Built With
- **Language:** Clarity
- **Blockchain:** Stacks
- **Development Tool:** Clarinet
- **Testing Framework:** Clarinet Testing Suite

### Smart Contract Design Principles
- **No cross-contract calls:** Each contract is self-contained
- **No trait usage:** Simplified implementation without trait dependencies
- **Data integrity:** Immutable records with timestamp verification
- **Access control:** Role-based permissions for critical functions
- **Transparency:** All transactions and state changes are publicly verifiable

## Installation

### Prerequisites
- [Clarinet](https://github.com/hirosystems/clarinet) installed
- Node.js (for running tests)
- Git

### Setup
```bash
# Clone the repository
git clone https://github.com/ahmadlokogoma1-prog/Watershed-Nutrient-Trading.git

# Navigate to project directory
cd Watershed-Nutrient-Trading

# Install dependencies
npm install

# Check contract syntax
clarinet check

# Run tests
clarinet test
```

## Usage

### Registering a Facility
Facilities must first register in the facility-registry contract with their baseline loads and permit caps.

### Recording Loads
The load-oracle contract accepts measurements from authorized reporters using flow-weighted concentrations, grab samples, or modeled estimates.

### Calculating Trading Ratios
The equivalency-engine applies spatial delivery factors and cross-sector ratios to determine equivalent nutrient reductions.

### Minting Credits
Once reductions are verified in the load-oracle, credits can be minted in the credit-ledger based on the equivalency calculations.

### Trading Credits
Credit holders can transfer credits to other participants who need them for compliance.

### Compliance Settlement
At the end of each reporting period, the compliance-settlement contract verifies that each facility's actual loads (minus retired credits) meet their permit requirements.

## Contract Interactions Flow

```
1. Facility Registration (facility-registry)
2. Load Monitoring (load-oracle)
3. Equivalency Calculation (equivalency-engine)
4. Credit Generation (credit-ledger)
5. Credit Trading (credit-ledger)
6. Compliance Verification (compliance-settlement)
```

## Data Models

### Facility
- ID
- Name
- Type (WWTP, Farm, BMP)
- Owner
- Baseline loads (N, P)
- Permit caps
- Location coordinates

### Load Record
- Facility ID
- Timestamp
- Nutrient type
- Load amount
- Measurement method
- Reporter

### Credit
- ID
- Facility ID
- Nutrient type
- Amount
- Vintage (year generated)
- Status (active/retired)
- Expiration date

### Trading Ratio
- Source sector
- Target sector
- Nutrient type
- Ratio
- Delivery factor
- Attenuation factor

## Governance and Administration

The system includes administrative functions for:
- Updating trading ratios
- Approving new measurement methodologies
- Managing reporter credentials
- Setting compliance periods
- Adjusting penalty rates

## Future Enhancements

- Integration with IoT sensor networks for automated load reporting
- Machine learning models for improved load predictions
- Multi-watershed trading capabilities
- Carbon credit integration
- Mobile application for field data collection
- Advanced analytics dashboard

## Contributing

Contributions are welcome! Please follow these guidelines:
1. Fork the repository
2. Create a feature branch
3. Write tests for new functionality
4. Ensure all tests pass with `clarinet test`
5. Submit a pull request with a clear description

## License

This project is licensed under the MIT License.

## Contact

- **GitHub:** [@ahmadlokogoma1-prog](https://github.com/ahmadlokogoma1-prog)
- **Email:** ahmadlokogoma1@gmail.com

## Acknowledgments

This system is designed to support water quality improvement efforts and promote market-based environmental solutions. Special thanks to the Stacks and Clarinet communities for their excellent development tools.

## Disclaimer

This is experimental software for demonstration purposes. Use in production environments should only occur after thorough auditing and testing. Regulatory approval may be required before deployment in actual nutrient trading programs.
