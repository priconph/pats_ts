 Check these by hand (search results from your code)
  ! Dates in JSON output are now ISO-8601 UTC (2019-12-02T20:01:00.283041Z). Add serializeDate() to models if your JS expects the old format
      app/Http/Controllers/OQCVIRController_03162020.php:247:        return response()->json(['ins_result_by_id' => $ins_result_by_id, 'packing_code' => $packing_code, 'po_no' => $po_no, 'dis_packing_code' => $dis_packing_code]);
      app/Http/Controllers/OQCVIRController_03162020.php:253:        return response()->json(['po_details' => $po_details]);
      app/Http/Controllers/OQCVIRController_03162020.php:435:        return response()->json(['oqc_details' => $oqc_details, 'devices' => $devices, 'series' => $series, 'total' => $total, 'd_qty' => $d_qty]);
      app/Http/Controllers/OQCVIRController_03162020.php:449:            return response()->json(['result' => "2"]); //invalid employee no.
      app/Http/Controllers/OQCVIRController_03162020.php:453:            return response()->json(['result' => "3"]); // more than 3rd sub
      app/Http/Controllers/OQCVIRController_03162020.php:480:            return response()->json(['result' => '0', 'error' => $validator->messages()]);
      app/Http/Controllers/OQCVIRController_03162020.php:505:                    return response()->json(['result' => "1"]);
      app/Http/Controllers/OQCVIRController_03162020.php:509:                    return response()->json(['result' => $e]);
      app/Http/Controllers/OQCVIRController_03162020.php:540:                            return response()->json(['result' => "1"]);
      app/Http/Controllers/OQCVIRController_03162020.php:545:                            return response()->json(['result' => $e]);
      app/Http/Controllers/OQCVIRController_03162020.php:570:                            return response()->json(['result' => "1"]);
      app/Http/Controllers/OQCVIRController_03162020.php:574:                            return response()->json(['result' => $e]);
      app/Http/Controllers/OQCVIRController_03162020.php:601:                        return response()->json(['result' => "1"]);
      app/Http/Controllers/OQCVIRController_03162020.php:605:                        return response()->json(['result' => $e]);
      app/Http/Controllers/OQCVIRController_03162020.php:627:                        return response()->json(['result' => "1"]);
      app/Http/Controllers/OQCVIRController_03162020.php:631:                        return response()->json(['result' => $e]);
      app/Http/Controllers/OQCVIRController_03162020.php:646:        return response()->json(['user_details' => $user_details]);
      app/Http/Controllers/ModeOfDefectController.php:152:            return response()->json(['result' => '0', 'error' => $validator->messages()]);
      app/Http/Controllers/ModeOfDefectController.php:171:                return response()->json(['result' => "1"]);
      app/Http/Controllers/ModeOfDefectController.php:176:                return response()->json(['result' => "0"]);
