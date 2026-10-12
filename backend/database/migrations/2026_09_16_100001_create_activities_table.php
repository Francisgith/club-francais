<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    public function up(): void
    {
        Schema::create('activities', function (Blueprint $table) {
            $table->id();
            $table->string('title');
            $table->text('description');
            $table->date('event_date');
            $table->string('time')->nullable();
            $table->string('location');
            $table->string('category')->default('Général'); // ex: 'Débat', 'Atelier', 'Culturel', 'Sport'
            $table->string('image_url')->nullable();
            $table->integer('capacity')->default(50);
            $table->enum('status', ['ouvert', 'complet', 'termine'])->default('ouvert');
            $table->timestamps();
        });
    }

    public function down(): void
    {
        Schema::dropIfExists('activities');
    }
};
