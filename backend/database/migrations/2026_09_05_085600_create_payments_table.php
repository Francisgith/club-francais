<?php

use Illuminate\Database\Migrations\Migration;
use Illuminate\Database\Schema\Blueprint;
use Illuminate\Support\Facades\Schema;

return new class extends Migration
{
    /**
     * Run the migrations.
     */
    public function up(): void
    {
        Schema::create('payments', function (Blueprint $table) {
            $table->id();
            $table->foreignId('member_id')->constrained('members')->onDelete('cascade');
            $table->decimal('amount', 10, 2);
            $table->string('for_month', 7); // Format: YYYY-MM (ex: 2026-09)
            $table->date('payment_date');
            $table->enum('payment_method', ['especes', 'mobile_money', 'virement', 'carte', 'autre'])->default('especes');
            $table->string('payment_operator')->nullable(); // Ex: Orange Money, Wave, MTN, Virement BOA
            $table->string('transaction_reference')->nullable();
            $table->string('receipt_number')->nullable()->unique();
            $table->enum('status', ['valide', 'en_attente', 'annule'])->default('valide');
            $table->text('notes')->nullable();
            $table->foreignId('recorded_by')->nullable()->constrained('users')->nullOnDelete();
            $table->timestamps();
        });
    }

    /**
     * Reverse the migrations.
     */
    public function down(): void
    {
        Schema::dropIfExists('payments');
    }
};
