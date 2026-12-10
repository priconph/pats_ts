<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class PackingCode extends Model
{
    protected $table = 'packing_codes';
	protected $connection  = 'mysql';
}
