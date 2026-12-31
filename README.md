# VEYGO – Smart Campus Ride Booking Application

**An independent Flutter-based passenger and driver ride-booking project.**

## About VEYGO

VEYGO is a campus-oriented ride-booking platform designed to connect passengers and drivers through dedicated mobile experiences.

## Technology Stack

- Flutter and Dart
- PHP and WordPress
- MySQL
- Firebase
- REST APIs
- Android

## Core Features

- Passenger and driver applications
- User authentication and session management
- Ride booking and driver assignment
- Driver availability management
- OTP-based ride verification
- GPS and location-based functionality
- Wallet and financial workflow infrastructure
- Backend security hardening

## Security Engineering

- OTP encryption and verification
- Session revocation
- Atomic rate limiting
- OTP tampering and replay protection
- Payment eligibility safeguards

## Project Structure

| Directory | Description |
|---|---|
| lib/ | Flutter application source |
| android/ | Android configuration |
| assets/ | Application assets |
| test/ | Automated tests |
| ios/ | iOS configuration |
| web/ | Flutter web configuration |

## Development Status

Core application development and backend security implementation have been completed.

Final hosting, end-to-end integration testing and deployment remain pending.

Live payments are disabled. Financial functionality is intended for controlled testing.

## Project Purpose

Developed as an independent software engineering project to demonstrate mobile application development, backend integration, database architecture and application security.

## Author

Independent personal software development project.

## Setup Requirements

1. Install Flutter and Android Studio.
2. Clone this repository.
3. Run `flutter pub get`.
4. Create your own Firebase project.
5. Configure Firebase using FlutterFire CLI.
6. Add your Android Firebase configuration.
7. Configure the backend API endpoint.
8. Run the application using `flutter run`.

### Firebase Configuration

Firebase configuration files are intentionally excluded from this repository.

Each developer must configure their own Firebase project before running the application.

### Backend Configuration

Configure the PHP backend URL and required API settings before using application features that depend on the backend.

