extends RefCounted
## Artist-authored, visual-only cues. Each casting follows the hand/prop in its actual texture.
## role: speaker, idle line, pigment, hand/tool pivot, falloff, stroke, beat period.
const ROLES := {
	"guild":["모집관 에른","먼 길을 왔군. 계약서 맨 아래, 네 이름을 읽고 서명해.","ecc184",Vector2(.77,.35),Vector2(.27,.30),Vector2(-.028,.047),3.5],
	"lodge":["숙소지기 볼트","잔은 여기 두고, 젖은 망토는 불 곁에 걸게.","edaa72",Vector2(.41,.55),Vector2(.28,.23),Vector2(-.017,-.052),4.1],
	"treatment":["치유사 세아","손을 이리 주세요. 맥박부터 짚어 볼게요.","92d5b1",Vector2(.46,.49),Vector2(.20,.24),Vector2(.027,-.029),3.8],
	"store":["상인 니르","동전 하나도 다시 잽니다. 저울이 먼저 멎어야죠.","e6c781",Vector2(.69,.47),Vector2(.20,.28),Vector2(.033,.032),3.1],
	"manor":["집사 레온","봉랍이 마르기 전까지는 결정을 바꾸실 수 있습니다.","c4c5a9",Vector2(.32,.74),Vector2(.27,.24),Vector2(.021,-.045),4.7],
	"blacksmith":["대장장이 바렌","불빛 말고 쇳소리를 들어. 금이 가면 소리가 먼저 달라져.","f4b67b",Vector2(.85,.62),Vector2(.20,.43),Vector2(-.041,-.086),3.3],
	"warehouse":["창고지기 막스","장부의 잉크가 마르면, 짐표와 한 번 더 맞춰 보지.","c5cc91",Vector2(.37,.42),Vector2(.31,.24),Vector2(.034,.021),3.6],
	"training":["교관 아라","날을 보지 마라. 상대의 앞발부터 봐.","dac7ab",Vector2(.32,.18),Vector2(.36,.26),Vector2(.019,-.035),2.85],
	"magic":["학자 이벨","지팡이 끝을 보세요. 균열 쪽으로 불꽃이 기울지요?","c3a7ef",Vector2(.30,.24),Vector2(.19,.44),Vector2(.036,-.027),4.3],
	"memorial":["기록사 오르","향이 다 타도 이름은 남습니다. 천천히 읽으세요.","b4c8d3",Vector2(.29,.64),Vector2(.22,.35),Vector2(.046,-.018),5.1],
	"dungeon":["문지기 레프","등불이 돌아올 길을 비춥니다. 들어가기 전 대열을 세우세요.","c2afe9",Vector2(.80,.36),Vector2(.23,.31),Vector2(.035,.044),4.2]
}
## [shape, line after confirmed action, neutral line while inspecting (never a receipt)].
const BEATS := {
	"recruit":["contract","이름 하나 더. 인장은 내가 찍겠네.","계약서 한 장을 꺼내 놓지."],
	"recruit_many":["contract","새 이름들을 명부에 모두 옮겼네.","여러 장이라도 서명은 한 사람씩."],
	"party_add":["banner","네 자리를 비워 뒀어. 대열에 서게.","대열을 짜는 동안 배낭은 여기에."],
	"party_remove":["bunk","자, 침상 하나 비었네. 신발부터 벗고.","다음 출진인지, 휴식인지 먼저 정하게."],
	"dismiss":["road","문간까지 배웅해 주지. 길이 멀 테니.","아직 보내지 않았어. 조건을 다시 읽게."],
	"feast":["steam","그릇을 돌려! 식기 전에 한 숟갈씩.","솥을 봐 두지. 배급은 자네가 정해."],
	"potion":["drop","마개를 열었어요. 잔에 남은 한 방울까지 쓰세요.","비약인가요? 봉인은 아직 그대로예요."],
	"incense":["smoke","심지에 불을 옮겼어요. 향이 골목까지 가겠죠.","이 향은 뚜껑을 열 때 피우는 겁니다."],
	"scroll":["chart","정찰 표식을 지도에 옮겼어요. 잉크를 조심해요.","지도라면 접힌 선부터 펴 보세요."],
	"mana":["gem","결정 하나, 잡석 없이 건넸습니다.","빛에 비춰 보세요. 아직 저울 위에 있어요."],
	"festival":["ribbon","광장으로 칙서를 보냈습니다. 문을 열어 두지요.","깃발은 준비해 두었습니다."],
	"guard":["shield","변경으로 파견장을 보냈습니다.","대기 중인 경비대를 부를 수 있습니다."],
	"tax":["coins","금고에 들였습니다. 민가의 표정도 살피시지요.","아직 세금을 거두지 않았습니다."],
	"upgrade":["brick","준공 인장을 찍었습니다. 장부에도 적지요.","기초석부터 확인해 보겠습니다."],
	"sell":["coins","짐표 하나 줄 긋고, 금화는 금고로.","매각할 결정과 매입가를 함께 살펴보게."],
	"relief":["grain","마지막 자루도 보냈네. 골목 끝까지 닿을 걸세.","쌀자루 묶음을 세어 두었네."],
	"pray":["halo","마지막 종이 울렸어요. 이제 숨을 고르세요.","기도를 올릴까요? 아직 종은 치지 않았어요."],
	"recovery":["cross","붕대 매듭을 풀었어요. 다음 출진까지 쉬세요.","상처와 빈 침대를 먼저 살펴볼게요."],
	"cure":["untie","매듭을 풀었어요. 몸을 천천히 움직여 보세요.","치료할 후유증을 확인해 주세요."],
	"dope_up":["rising","약이 맞았어요. 출진 전에 변화를 꼭 확인하세요.","약의 반응은 투여 전엔 알 수 없어요."],
	"dope_down":["falling","반응이 거꾸로 왔군요. 무리하지 마세요.","효과가 나쁠 가능성도 있어요."],
	"train":["slash","그래, 그 발이다. 오늘 동작은 몸이 기억할 거다.","발끝과 칼끝을 맞추고 기다려."],
	"suppress":["ward","원을 닫았습니다. 균열의 떨림이 잦아들어요.","바깥 원부터 읽으세요. 아직 봉인 전입니다."],
	"synth":["gem","결정이 맺혔군요. 집게로 옮기겠습니다.","연성할 때는 도가니를 비워 두세요."],
	"honor":["petals","꽃을 놓았습니다. 잠시 아무 말도 하지요.","여기, 꽃을 둘 자립니다."],
	"formal":["petals","이름 곁에 유품을 모셨습니다.","비문에 올릴 이름을 확인해 주세요."],
	"pauper":["candle","작은 불 하나라도 남겨 두었습니다.","간소히 모시는 길도 있습니다."],
	"exploit_seal":["shard","갈라진 향로에 봉인의 흔적이 남았군요.","이름을 힘으로 바꾸면 되돌리지 못합니다."],
	"exploit_buff":["thorn","축복이 맺혔지만, 장부의 낙인은 남습니다.","남길 것과 잃을 것을 다시 읽으세요."],
	"chronicle":["chronicle","","기록은 고칠 수 없습니다. 어느 세대를 찾으시나요?"],
	"relics":["contract","","함을 열기 전, 유품 주인의 이름부터 읽어 주세요."],
	"prep":["lantern","","등불을 올려 두지. 준비실에서 배치를 확인하시오."],
	"gear_weapon":["tool","","칼날을 옆으로 세워 봐. 패인 곳부터 보일 거야."],
	"gear_armor":["shield","","갑옷은 이음매부터 본다. 판이 멀쩡해도 말이지."],
	"gear_helmet":["shield","","투구는 안쪽도 들여다봐. 눌린 테가 보이나?"],
	"gear_ring":["gem","","반지는 모루 끝에 놓게. 작은 금도 가까이선 보여."],
	"gear":["tool","","홈과 날을 먼저 보자. 아직 두드리진 않았어."],
	"odds":["chart","","쇠를 두드리기 전에 확률표부터 읽게."],
	"protect":["shield","","촉매제는 표시만 해 뒀어. 아직 쓰지 않았지."],
	"strike_good":["spark","울림이 곱군. 원하는 단계까지 올랐어.","온도가 오를 때까지 기다려."],
	"strike_bad":["unstable","날이 떨리는군. 불안정해졌어. 단계는 그대로야.","결과는 모루가 말해 줄 거야."],
	"strike_break":["crack","금이 갔어. 다음 일은 강화가 아니라 수리야.","수리가 먼저일 수도 있네."],
	"repair":["rivet","금 간 자리를 이었어. 다시 쓸 수 있겠군.","리벳을 맞추기 전엔 수리가 끝난 게 아니지."],
	"stabilize":["ward","떨림이 멎었군. 안정 상태야.","균형부터 맞추는 작업이야."],
	"dispatch":["banner","","준비실에서 대열을 정할 수 있소. 아직 출진은 아니오."]
}
const REFUSALS := {
	"guild":"계약서는 접어 두지. 비용과 남은 자리를 다시 보게.",
	"lodge":"아직 자리를 옮기진 않았네. 명단부터 맞춰 보자고.",
	"treatment":"지금은 시술할 수 없어요. 대상과 빈자리를 다시 볼게요.",
	"store":"이대로는 거래가 안 돼요. 지갑과 값을 다시 보세요.",
	"manor":"인장을 찍지 않았습니다. 집행 조건을 다시 살피지요.",
	"blacksmith":"손을 멈췄어. 이번 작업은 반영되지 않았네.",
	"warehouse":"짐표를 남겨 뒀네. 재고가 맞아야 내보내지.",
	"training":"아직 훈련을 시작할 수 없다. 대상과 비용을 확인해라.",
	"magic":"아직 원을 닫지 않았습니다. 조건을 다시 맞추지요.",
	"memorial":"비문은 그대로입니다. 지금은 의식을 치를 수 없군요.",
	"dungeon":"아직 문을 열지 않았소. 대열을 먼저 확인하시오."
}
const STATUS := {"idle":"근무 중","inspect":"살펴보기","done":"집행 결과","risk":"주의 결과","blocked":"집행 보류"}

static func reduced() -> bool:
	return bool(SettingsManager.gameplay.get("reduced_motion",false)) or bool(SettingsManager.gameplay.get("photosensitivity",false))

static func cue(role_id:String, action:String="", mode:String="idle") -> Dictionary:
	var role: Array = ROLES[role_id]
	var beat: Array = BEATS.get(action,["ring","",role[1]])
	var line: String = role[1]
	if mode == "blocked":
		line = str(REFUSALS[role_id])
	elif mode == "inspect":
		line = str(beat[2])
	elif mode in ["done","risk"]:
		line = str(beat[1])
	if line.is_empty(): line = str(role[1])
	return {"role":role_id,"action":action,"mode":mode,"shape":("stop" if mode=="blocked" else beat[0]),"speaker":role[0],"line":line,"stamp":Time.get_ticks_msec()}
