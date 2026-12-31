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


<!-- VEYGO_SCREENSHOTS_START -->

# VEYGO Application Gallery

## Branding & Authentication
### startup screen.png

![VEYGO](assets/screenshots/startup%20screen.png)

### login screen.png

![VEYGO](assets/screenshots/login%20screen.png)

### passenger login.png

![VEYGO](assets/screenshots/passenger%20login.png)

## Passenger Application

### passenger dashboard.png

![VEYGO](assets/screenshots/passenger%20dashboard.png)

### passenger choose location.png

![VEYGO](assets/screenshots/passenger%20choose%20location.png)

### passenger location map.png

![VEYGO](assets/screenshots/passenger%20location%20map.png)

### passenger booking screen.png

![VEYGO](assets/screenshots/passenger%20booking%20screen.png)

### passenger booking confirmation.png

![VEYGO](assets/screenshots/passenger%20booking%20confirmation.png)

### passenger booking confirmation 2.png

![VEYGO](assets/screenshots/passenger%20booking%20confirmation%202.png)

### passenger finding ride.png

![VEYGO](assets/screenshots/passenger%20finding%20ride.png)

### passenger ride page.png

![VEYGO](assets/screenshots/passenger%20ride%20page.png)

### passenger rides.png

![VEYGO](assets/screenshots/passenger%20rides.png)

### passenger wallet.png

![VEYGO](assets/screenshots/passenger%20wallet.png)

### passenger account section.png

![VEYGO](assets/screenshots/passenger%20account%20section.png)

## Driver Application

### driver dashboard.png

![VEYGO](assets/screenshots/driver%20dashboard.png)

### driver ride request.png

![VEYGO](assets/screenshots/driver%20ride%20request.png)

### driver pickup page.png

![VEYGO](assets/screenshots/driver%20pickup%20page.png)

### driver ride confirmtion.png

![VEYGO](assets/screenshots/driver%20ride%20confirmtion.png)

### driver otp confirmation.png

![VEYGO](assets/screenshots/driver%20otp%20confirmation.png)

### driver ride completed.png

![VEYGO](assets/screenshots/driver%20ride%20completed.png)

### driver earnings.png

![VEYGO](assets/screenshots/driver%20earnings.png)

## Backend Architecture

### veygo backend plugins.png

![VEYGO](assets/screenshots/veygo%20backend%20plugins.png)

<!-- VEYGO_SCREENSHOTS_END -->

