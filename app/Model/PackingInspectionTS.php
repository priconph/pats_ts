<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class PackingInspectionTS extends Model
{
    protected $table = 'packing_inspection_ts';
	protected $connection  = 'mysql';
}
