<?php

namespace App\Model;

use App\Support\LegacyModel as Model;
use App\User;

class DEStationOperators extends Model
{
    //
    protected $table = 'de_station_operators';
    protected $connection = 'mysql';

	public function operator_info(){
        return $this->hasOne(User::class, 'id', 'operator_id');
    }
}
