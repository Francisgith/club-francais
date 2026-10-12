<?php

namespace Database\Seeders;

use App\Models\Activity;
use App\Models\Member;
use App\Models\Payment;
use App\Models\User;
use App\Models\VideoLesson;
use Illuminate\Database\Seeder;
use Illuminate\Support\Facades\Hash;

class DatabaseSeeder extends Seeder
{
    public function run(): void
    {
        // 1. Administrateur du Club
        $admin = User::updateOrCreate(
               ['email' => 'admin@club.com'],
            [
                'name' => 'Responsable Admin',
                'password' => Hash::make('password123'),
                'role' => 'admin',
                'status' => 'active',
                'phone' => '+33 1 42 68 00 00',
            ]
        );

        // 2. Membres du Club
        $m1 = Member::firstOrCreate(
            ['email' => 'amadou.diallo@email.com'],
            [
                'first_name' => 'Amadou',
                'last_name' => 'Diallo',
                'phone' => '+221 77 123 45 67',
                'category' => 'Membre d\'honneur',
                'monthly_fee' => 1000,
                'joined_date' => '2024-01-15',
                'status' => 'actif',
                'address' => 'Dakar, Plateau',
                'notes' => 'Membre fondateur, très actif',
            ]
        );

        $m2 = Member::firstOrCreate(
            ['email' => 'marie.traore@email.com'],
            [
                'first_name' => 'Marie',
                'last_name' => 'Traoré',
                'phone' => '+225 07 44 55 66',
                'category' => 'Membre standard',
                'monthly_fee' => 1000,
                'joined_date' => '2024-03-10',
                'status' => 'actif',
                'address' => 'Abidjan, Cocody',
                'notes' => 'Responsable événementielle',
            ]
        );

        $m3 = Member::firstOrCreate(
            ['email' => 'koffi.jean@email.com'],
            [
                'first_name' => 'Koffi',
                'last_name' => 'Jean',
                'phone' => '+228 90 12 34 56',
                'category' => 'Membre standard',
                'monthly_fee' => 1000,
                'joined_date' => '2024-05-20',
                'status' => 'actif',
                'address' => 'Lomé, Bè',
                'notes' => 'Paiement régulier par virement',
            ]
        );

        // 3. Utilisateur Membre Actif (pour tester la connexion côté Membre)
        User::updateOrCreate(
            ['email' => 'amadou.diallo@email.com'],
            [
                'name' => 'Amadou Diallo',
                'password' => Hash::make('password123'),
                'role' => 'member',
                'status' => 'active',
                'phone' => '+221 77 123 45 67',
                'member_id' => $m1->id,
            ]
        );

        // 4. Utilisateur en attente de validation admin (pour tester l'approbation)
        User::updateOrCreate(
            ['email' => 'claire.bernard@email.com'],
            [
                'name' => 'Claire Bernard',
                'password' => Hash::make('password123'),
                'role' => 'member',
                'status' => 'pending_approval',
                'phone' => '+33 6 88 99 00 11',
            ]
        );

        // 5. Utilisateur en attente de vérification OTP email
        User::updateOrCreate(
            ['email' => 'lucas.petit@email.com'],
            [
                'name' => 'Lucas Petit',
                'password' => Hash::make('password123'),
                'role' => 'member',
                'status' => 'pending_verification',
                'verification_code' => '123456',
                'phone' => '+33 7 11 22 33 44',
            ]
        );

       

        // 7. Activités du Club
        Activity::firstOrCreate(
            ['title' => 'Soirée Débat : Littérature & Francophonie'],
            [
                'description' => 'Discussion ouverte autour des chefs-d\'œuvre de la littérature francophone contemporaine, suivie d\'un cocktail d\'échange.',
                'event_date' => now()->addDays(5)->toDateString(),
                'time' => '18h30 - 21h00',
                'location' => 'Salle Richelieu, Club Français',
                'category' => 'Débat',
                'capacity' => 45,
                'status' => 'ouvert',
            ]
        );

        Activity::firstOrCreate(
            ['title' => 'Atelier Éloquence : Prendre la parole en public'],
            [
                'description' => 'Exercices pratiques de prise de parole, gestion du trac, respiration et techniques de conviction.',
                'event_date' => now()->addDays(12)->toDateString(),
                'time' => '15h00 - 17h30',
                'location' => 'Auditorium Saint-Germain',
                'category' => 'Atelier',
                'capacity' => 30,
                'status' => 'ouvert',
            ]
        );

        Activity::firstOrCreate(
            ['title' => 'Rencontre Culturelle & Dégustation Gastronomique'],
            [
                'description' => 'Découverte des traditions culinaires régionales françaises et dégustation animée par un chef invité.',
                'event_date' => now()->addDays(20)->toDateString(),
                'time' => '19h00 - 22h00',
                'location' => 'Espace Convivialité',
                'category' => 'Culturel',
                'capacity' => 60,
                'status' => 'ouvert',
            ]
        );

        Activity::firstOrCreate(
            ['title' => 'Café Français & Conversation Libre'],
            [
                'description' => 'Matinée d\'échange informel entre adhérents autour d\'un café croissant pour pratiquer et échanger des idées.',
                'event_date' => now()->addDays(25)->toDateString(),
                'time' => '10h00 - 12h00',
                'location' => 'Salon Bleu',
                'category' => 'Échange',
                'capacity' => 25,
                'status' => 'ouvert',
            ]
        );

        // 8. Leçons en Vidéo
        VideoLesson::firstOrCreate(
            ['title' => 'Maîtriser les accords complexes du participe passé'],
            [
                'description' => 'Toutes les règles clés expliquées simplement avec des exemples concrets pour ne plus faire d\'erreur.',
                'category' => 'Grammaire',
                'level' => 'Intermédiaire',
                'video_url' => 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
                'duration' => '14 min',
                'views_count' => 128,
            ]
        );

        VideoLesson::firstOrCreate(
            ['title' => 'L\'art du discours : techniques oratoires & posture'],
            [
                'description' => 'Comment structurer votre discours, capter l\'attention de l\'auditoire et projeter votre voix efficacement.',
                'category' => 'Éloquence',
                'level' => 'Avancé',
                'video_url' => 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
                'duration' => '22 min',
                'views_count' => 95,
            ]
        );

        VideoLesson::firstOrCreate(
            ['title' => 'Vocabulaire professionnel et négociation en français'],
            [
                'description' => 'Les tournures de phrases diplomatiques et le lexique incontournable des affaires et réunions.',
                'category' => 'Affaires',
                'level' => 'Tous niveaux',
                'video_url' => 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
                'duration' => '18 min',
                'views_count' => 210,
            ]
        );

        VideoLesson::firstOrCreate(
            ['title' => 'Les 10 figures de style indispensables'],
            [
                'description' => 'Métaphores, oxymores, anaphores : apprenez à enrichir vos écrits et vos prises de parole.',
                'category' => 'Littérature',
                'level' => 'Débutant',
                'video_url' => 'https://www.youtube.com/watch?v=dQw4w9WgXcQ',
                'duration' => '12 min',
                'views_count' => 74,
            ]
        );
    }
}
