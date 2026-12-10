<?php

namespace App\Model;

use App\Support\LegacyModel as Model;

class UserLevel extends Model
{
    //
    protected $table = 'user_levels';
    protected $connection = 'mysql';
}
