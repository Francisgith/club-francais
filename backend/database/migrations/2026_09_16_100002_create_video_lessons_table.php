<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('video_lessons', function (Blueprint $table) {
            $table->id();
            $table->string('title');
            $table->text('description')->nullable();
            $table->string('category')->default('Général'); // ex: 'Grammaire', 'Éloquence', 'Vocabulaire', 'Littérature'
            $table->string('level')->default('Tous niveaux'); // ex: 'Débutant', 'Intermédiaire', 'Avancé'
            $table->string('video_url');
            $table->string('thumbnail_url')->nullable();
            $table->string('duration')->nullable(); // ex: '15 min', '24 min'
            $table->integer('views_count')->default(0);
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('video_lessons');
    }
};
