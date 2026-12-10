# Firefly

Firefly is a peer-to-peer messaging application built with Flutter. It aims to enable communication between devices without requiring an internet connection or centralized messaging servers.

The application uses direct wireless connections to discover nearby devices and exchange data. Its planned mesh architecture will allow participating devices to forward messages between one another, creating a decentralized communication network.

## How It Works

Firefly uses peer-to-peer communication to establish connections between nearby devices.

Each device running the application can communicate directly with other discovered devices. The planned mesh functionality will extend this architecture by allowing devices to relay messages between users who are not within direct communication range.

The network will use dynamic routing rather than relying on fixed communication paths. Devices will be able to join and leave the network while message forwarding adapts to available connections.


## Features

Firefly includes messaging, contact management, local message storage, device discovery, connection management, file transfer and voice communication.


## Communication

Communication between devices is handled through a native Android implementation using Wi-Fi Direct.

Flutter communicates with the native layer through platform channels, keeping the application logic separate from the underlying communication implementation.


## Mesh Network

Multi-hop communication is planned as part of the mesh architecture. Devices will be able to forward messages for other users, allowing communication across multiple connections.

The routing system will handle message forwarding, duplicate detection and changes in network topology.


## Future Development

Firefly is actively being developed. Work continues on communication reliability, mesh routing, message synchronization, background communication, battery optimization and connection management.


## Technology Stack

| Technology | Purpose |
|---|---|
| Flutter | Application framework |
| Dart | Application logic |
| Kotlin | Native Android implementation |
| Wi-Fi Direct | Peer-to-peer connectivity |
| Riverpod | State management |
| Drift | Local database |

### Project status
Firefly is currently under development.
