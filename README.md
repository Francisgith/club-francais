# 🏆 Club Manager - Gestion des Membres & Cotisations Mensuelles

Application complète pour la gestion des membres d'un club et le suivi des paiements de cotisations/participations mensuelles.

- **Application Mobile** : React Native (Expo) avec design moderne et intuitif
- **Backend & API** : Laravel 11 (PHP 8.5+, SQLite, Sanctum, CORS)

---

## 📱 Fonctionnalités Principales

### 1. Gestion Complète des Membres
- 👥 Liste des membres avec recherche instantanée (nom, téléphone, email).
- 🏷️ Filtres rapides : **Tous**, **À jour** (vert), **En retard** (rouge).
- 📋 Fiche profil détaillée par membre :
  - Historique complet de ses versements avec reçus numériques.
  - Statut de sa cotisation pour le mois en cours.
  - Bouton d'action directe pour encaisser le mois en cours.
- ➕ Inscription facile d'un nouveau membre (nom, prénom, téléphone, catégorie, montant de cotisation mensuelle).

### 2. Suivi et Modes de Paiement des Cotisations
- 💳 **Encaissement mensuel flexible** :
  - Choix du membre et du mois concerné (ex: `2026-09`, `2026-08`, etc.).
  - Sélection visuelle du mode de paiement :
    - 💵 **Espèces (Cash)**
    - 📱 **Mobile Money** (Wave, Orange Money, MTN Mobile Money, Moov Money, etc.) avec opérateur et n° de transaction.
    - 🏛️ **Virement Bancaire** (Nom de la banque, référence bancaire).
    - 💳 **Carte Bancaire**
- 🧾 **Reçu numérique automatique** :
  - Génération automatique d'un numéro de reçu unique (ex: `REC-202609-923F`).
  - Affichage et consultation du reçu officiel à tout moment.
  - Détection et alerte anti-doublon si le mois a déjà été réglé.

### 3. Tableau de Bord Financier (Dashboard)
- 📊 KPIs en temps réel :
  - Montant total encaissé pour le mois sélectionné.
  - Reste à percevoir (impayés).
  - Taux de recouvrement mensuel (barre de progression en %).
- 📈 Répartition des encaissements par mode de paiement (Espèces vs Mobile Money vs Virement).
- ⚠️ Liste des membres en retard avec bouton **"Encaisser"** en 1 clic.
- 🕒 Historique des derniers versements.

---

## 🚀 Démarrage Rapide

### 1. Démarrer le Backend Laravel

Ouvrez un terminal dans le dossier `backend/` :

```bash
cd backend
php artisan serve
```
Le serveur démarre sur `http://127.0.0.1:8000`.

> **Note** : La base de données SQLite est déjà initialisée et pré-remplie avec des données de test réalistes (`admin@club.com` / `password123`, 6 membres et des historiques de versements).

Pour re-tester l'API à tout moment :
```bash
php test_api.php
```

---

### 2. Démarrer l'Application Mobile React Native

Ouvrez un second terminal dans le dossier `mobile/` :

```bash
cd mobile
npx expo start
```

Vous aurez le choix :
- **Sur votre téléphone** : Scannez le QR Code affiché avec l'application **Expo Go** (Android) ou l'appareil photo (iOS).
- **Sur émulateur Android** : Appuyez sur `a`.
- **Sur navigateur Web** : Appuyez sur `w` (ou `npm run web`).

---

### 3. Configuration de l'IP pour tester sur téléphone réel (Expo Go)

Lorsque vous testez sur un vrai smartphone via le même réseau Wi-Fi :
1. Dans l'application mobile, appuyez sur l'icône **Paramètres ⚙️** en haut à droite.
2. Saisissez l'adresse IP locale de votre ordinateur (ex: `http://192.168.1.50:8000/api`).
3. Cliquez sur **"Tester la connexion"** puis **"Appliquer"**.
