<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class OQCDBM extends Model
{
    protected $table = 'hrisdb';
    protected $connection = 'mssql_oqcdbm';
}
