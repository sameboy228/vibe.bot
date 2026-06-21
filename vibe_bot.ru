import asyncio
import logging
import sys
import random
import math
import json
import os
from datetime import datetime, timedelta

from aiogram import Bot, Dispatcher, Router, F
from aiogram.enums import ContentType, ParseMode
from aiogram.filters import Command
from aiogram.fsm.context import FSMContext
from aiogram.fsm.state import State, StatesGroup
from aiogram.fsm.storage.memory import MemoryStorage
from aiogram.types import (
    Message,
    PreCheckoutQuery,
    LabeledPrice,
    SuccessfulPayment,
    InlineKeyboardMarkup,
    InlineKeyboardButton,
    CallbackQuery,
    ReplyKeyboardMarkup,
    KeyboardButton,
)

# ============ НАСТРОЙКИ ============
BOT_TOKEN = "8887329666:AAEUtjvMD2UcrJoRFV-_8O9lU_BGhps5SuM"  # ← ЗАМЕНИ НА СВОЙ ТОКЕН

# ============ ЛОГГИРОВАНИЕ ============
logging.basicConfig(level=logging.INFO, stream=sys.stdout)
logger = logging.getLogger(__name__)

# ============ JSON-БАЗА ДАННЫХ ============
DB_FILE = "vaibe_users.json"
LIKES_FILE = "vaibe_likes.json"
MATCHES_FILE = "vaibe_matches.json"

users = {}
likes = {}
matches = {}
daily_likes = {}


def save_users():
    data_to_save = {}
    for user_id, user_data in users.items():
        data_to_save[str(user_id)] = user_data.copy()
        if isinstance(data_to_save[str(user_id)].get("created_at"), datetime):
            data_to_save[str(user_id)]["created_at"] = data_to_save[str(user_id)]["created_at"].isoformat()
    with open(DB_FILE, "w", encoding="utf-8") as f:
        json.dump(data_to_save, f, ensure_ascii=False, indent=2)


def load_users():
    global users
    if os.path.exists(DB_FILE):
        with open(DB_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
            users = {int(k): v for k, v in data.items()}
            for user_data in users.values():
                if isinstance(user_data.get("created_at"), str):
                    user_data["created_at"] = datetime.fromisoformat(user_data["created_at"])


def save_likes():
    data_to_save = {str(k): v for k, v in likes.items()}
    with open(LIKES_FILE, "w", encoding="utf-8") as f:
        json.dump(data_to_save, f, ensure_ascii=False, indent=2)


def load_likes():
    global likes
    if os.path.exists(LIKES_FILE):
        with open(LIKES_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
            likes = {int(k): v for k, v in data.items()}


def save_matches():
    data_to_save = {str(k): v for k, v in matches.items()}
    with open(MATCHES_FILE, "w", encoding="utf-8") as f:
        json.dump(data_to_save, f, ensure_ascii=False, indent=2)


def load_matches():
    global matches
    if os.path.exists(MATCHES_FILE):
        with open(MATCHES_FILE, "r", encoding="utf-8") as f:
            data = json.load(f)
            matches = {int(k): v for k, v in data.items()}


def save_all_data():
    save_users()
    save_likes()
    save_matches()


def load_all_data():
    load_users()
    load_likes()
    load_matches()


# ============ FSM ДЛЯ СОЗДАНИЯ АНКЕТЫ ============
class ProfileCreate(StatesGroup):
    waiting_name = State()
    waiting_age = State()
    waiting_city = State()
    waiting_location = State()
    waiting_gender = State()
    waiting_interests = State()
    waiting_photo = State()
    waiting_voice = State()
    waiting_vibe_track = State()


# ============ FSM ДЛЯ РЕДАКТИРОВАНИЯ ============
class ProfileEdit(StatesGroup):
    waiting_name = State()
    waiting_age = State()
    waiting_city = State()
    waiting_interests = State()
    waiting_photo = State()
    waiting_voice = State()
    waiting_vibe_track = State()


# ============ ВСПОМОГАТЕЛЬНЫЕ ФУНКЦИИ ============

def get_main_keyboard():
    return ReplyKeyboardMarkup(
        keyboard=[
            [KeyboardButton(text="🔮 Смотреть анкеты"), KeyboardButton(text="💜 Мои лайки")],
            [KeyboardButton(text="💌 Мэтчи"), KeyboardButton(text="👤 Моя анкета")],
            [KeyboardButton(text="✏️ Изменить анкету"), KeyboardButton(text="🎵 Вайб-трек")],
            [KeyboardButton(text="👥 Вечеринка"), KeyboardButton(text="📍 Радар")],
            [KeyboardButton(text="💎 VIP-статус")]
        ],
        resize_keyboard=True
    )


def get_edit_keyboard():
    return InlineKeyboardMarkup(inline_keyboard=[
        [InlineKeyboardButton(text="👤 Изменить имя", callback_data="edit_name")],
        [InlineKeyboardButton(text="🎂 Изменить возраст", callback_data="edit_age")],
        [InlineKeyboardButton(text="📍 Изменить город", callback_data="edit_city")],
        [InlineKeyboardButton(text="💡 Изменить интересы", callback_data="edit_interests")],
        [InlineKeyboardButton(text="📸 Изменить фото", callback_data="edit_photo")],
        [InlineKeyboardButton(text="🎤 Изменить голосовое", callback_data="edit_voice")],
        [InlineKeyboardButton(text="🎵 Изменить трек", callback_data="edit_vibe")],
        [InlineKeyboardButton(text="❌ Отмена", callback_data="edit_cancel")]
    ])


def calculate_distance(lat1, lon1, lat2, lon2):
    if not all([lat1, lon1, lat2, lon2]):
        return 999
    R = 6371
    dlat = math.radians(lat2 - lat1)
    dlon = math.radians(lon2 - lon1)
    a = (math.sin(dlat / 2) ** 2 +
         math.cos(math.radians(lat1)) *
         math.cos(math.radians(lat2)) *
         math.sin(dlon / 2) ** 2)
    c = 2 * math.atan2(math.sqrt(a), math.sqrt(1 - a))
    return round(R * c, 1)


def calculate_compatibility(user1_id, user2_id):
    if user1_id not in users or user2_id not in users:
        return random.randint(60, 95)
    interests1 = set(users[user1_id].get("interests", "").lower().split(", "))
    interests2 = set(users[user2_id].get("interests", "").lower().split(", "))
    if not interests1 or not interests2:
        return random.randint(55, 90)
    common = interests1 & interests2
    total = interests1 | interests2
    if total:
        return min(98, int((len(common) / len(total)) * 100) + random.randint(-5, 5))
    return random.randint(50, 85)


def format_profile_card(user_id):
    if user_id not in users:
        return "❌ Анкета не найдена"
    p = users[user_id]
    vip_badge = "💎 VIP" if p.get("is_vip") else "💜"
    liked_me = len([uid for uid, lst in likes.items() if user_id in lst])
    username_display = f"@{p.get('username')}" if p.get('username') else "нет username"
    track_info = p.get("vibe_track", "Не указан")
    if p.get("audio_file_id"):
        track_info += " 🎵"
    if p.get("spotify_link"):
        track_info += f"\n🔗 {p['spotify_link']}"

    card = (
        f"👤 *ТВОЙ ПРОФИЛЬ*\n\n"
        f"🎭 Имя: *{p['name']}*\n"
        f"📱 Username: {username_display}\n"
        f"🎂 Возраст: *{p['age']}*\n"
        f"📍 Город: *{p['city']}*\n"
        f"💡 Интересы: _{p['interests']}_\n"
        f"🎵 Вайб-трек: `{track_info}`\n"
        f"💜 Статус: {vip_badge}\n"
        f"❤️ Лайков получено: *{liked_me}*\n"
        f"💌 Мэтчей: *{len(matches.get(user_id, []))}*"
    )
    return card


# ============ РОУТЕР И БОТ ============
router = Router()
bot = Bot(token=BOT_TOKEN)


# ============ /start ============
@router.message(Command("start"))
async def cmd_start(message: Message, state: FSMContext):
    user_id = message.from_user.id

    if user_id in users:
        users[user_id]["username"] = message.from_user.username
        save_users()

        if users[user_id].get("photo"):
            await message.answer_photo(
                users[user_id]["photo"],
                caption=format_profile_card(user_id),
                parse_mode=ParseMode.MARKDOWN,
                reply_markup=get_main_keyboard()
            )
        else:
            await message.answer(
                format_profile_card(user_id),
                parse_mode=ParseMode.MARKDOWN,
                reply_markup=get_main_keyboard()
            )
        return

    await message.answer(
        "🌙 *V A I B E* 🌙\n"
        "самый вайбовый бот для знакомств\n\n"
        "🎭 Давай создадим твою анкету!\n\n"
        "Как тебя называть? (имя или ник)",
        parse_mode=ParseMode.MARKDOWN
    )
    await state.set_state(ProfileCreate.waiting_name)


# ============ СОЗДАНИЕ АНКЕТЫ ============
@router.message(ProfileCreate.waiting_name)
async def create_name(message: Message, state: FSMContext):
    await state.update_data(name=message.text, username=message.from_user.username)
    await state.set_state(ProfileCreate.waiting_age)
    await message.answer("🎂 Сколько тебе лет?")


@router.message(ProfileCreate.waiting_age)
async def create_age(message: Message, state: FSMContext):
    if not message.text.isdigit() or int(message.text) < 14 or int(message.text) > 100:
        await message.answer("🚫 Введи реальный возраст (14-100)")
        return
    await state.update_data(age=int(message.text))
    await state.set_state(ProfileCreate.waiting_city)
    await message.answer("📍 Из какого ты города?")


@router.message(ProfileCreate.waiting_city)
async def create_city(message: Message, state: FSMContext):
    await state.update_data(city=message.text)
    kb = ReplyKeyboardMarkup(
        keyboard=[[KeyboardButton(text="📍 Отправить геолокацию", request_location=True)]],
        resize_keyboard=True,
        one_time_keyboard=True
    )
    await state.set_state(ProfileCreate.waiting_location)
    await message.answer("📍 Отправь геолокацию для радара\n(или напиши 'пропустить')", reply_markup=kb)


@router.message(ProfileCreate.waiting_location, F.location)
async def create_location(message: Message, state: FSMContext):
    await state.update_data(lat=message.location.latitude, lon=message.location.longitude)
    await state.set_state(ProfileCreate.waiting_gender)
    kb = InlineKeyboardMarkup(inline_keyboard=[
        [InlineKeyboardButton(text="💜 Девушка", callback_data="gender_female"),
         InlineKeyboardButton(text="💙 Парень", callback_data="gender_male")],
        [InlineKeyboardButton(text="🌈 Другое", callback_data="gender_other")]
    ])
    await message.answer("🎭 Кого ищем?", reply_markup=kb)


@router.message(ProfileCreate.waiting_location)
async def create_location_skip(message: Message, state: FSMContext):
    await state.update_data(lat=0, lon=0)
    await state.set_state(ProfileCreate.waiting_gender)
    kb = InlineKeyboardMarkup(inline_keyboard=[
        [InlineKeyboardButton(text="💜 Девушка", callback_data="gender_female"),
         InlineKeyboardButton(text="💙 Парень", callback_data="gender_male")],
        [InlineKeyboardButton(text="🌈 Другое", callback_data="gender_other")]
    ])
    await message.answer("🎭 Кого ищем?", reply_markup=kb)


@router.callback_query(F.data.startswith("gender_"))
async def create_gender(callback: CallbackQuery, state: FSMContext):
    gender = callback.data.replace("gender_", "")
    await state.update_data(gender=gender)
    await state.set_state(ProfileCreate.waiting_interests)
    await callback.message.answer("💡 Чем увлекаешься? Напиши через запятую\nНапример: музыка, кино, спорт")
    await callback.answer()


@router.message(ProfileCreate.waiting_interests)
async def create_interests(message: Message, state: FSMContext):
    await state.update_data(interests=message.text)
    await state.set_state(ProfileCreate.waiting_photo)
    await message.answer("📸 Отправь фото для анкеты")


@router.message(ProfileCreate.waiting_photo, F.photo)
async def create_photo(message: Message, state: FSMContext):
    await state.update_data(photo=message.photo[-1].file_id)
    kb = InlineKeyboardMarkup(inline_keyboard=[
        [InlineKeyboardButton(text="🎤 Записать", callback_data="record_voice")],
        [InlineKeyboardButton(text="⏭ Пропустить", callback_data="skip_voice")]
    ])
    await state.set_state(ProfileCreate.waiting_voice)
    await message.answer("🎤 Хочешь записать голосовое приветствие?", reply_markup=kb)


@router.message(ProfileCreate.waiting_photo)
async def create_photo_error(message: Message):
    await message.answer("📸 Отправь именно фото (не файл)")


@router.callback_query(F.data == "skip_voice")
async def create_skip_voice(callback: CallbackQuery, state: FSMContext):
    await state.update_data(voice=None)
    await state.set_state(ProfileCreate.waiting_vibe_track)
    await callback.message.answer(
        "🎵 Теперь ВАЙБ-ТРЕК!\n\n"
        "Отправь аудиофайл, ссылку Spotify/Apple Music\n"
        "или просто напиши название трека:"
    )
    await callback.answer()


@router.message(ProfileCreate.waiting_voice, F.voice)
async def create_voice(message: Message, state: FSMContext):
    await state.update_data(voice=message.voice.file_id)
    await state.set_state(ProfileCreate.waiting_vibe_track)
    await message.answer(
        "🎵 Отлично! Теперь ВАЙБ-ТРЕК!\n\n"
        "Отправь аудиофайл, ссылку или название трека:"
    )


@router.message(ProfileCreate.waiting_vibe_track)
async def create_vibe_track(message: Message, state: FSMContext):
    audio_file_id = None
    spotify_link = None
    vibe_track = None

    if message.audio:
        audio_file_id = message.audio.file_id
        vibe_track = message.audio.title or "Трек"
        if message.audio.performer:
            vibe_track = f"{message.audio.performer} - {vibe_track}"
    elif message.voice:
        audio_file_id = message.voice.file_id
        vibe_track = "🎤 Голосовой трек"
    elif message.text:
        text = message.text.strip()
        if any(link in text for link in ["spotify.com", "music.apple.com", "youtube.com", "youtu.be"]):
            spotify_link = text
            vibe_track = "🔗 Музыкальная ссылка"
        else:
            vibe_track = text
    else:
        await message.answer("🎵 Отправь аудиофайл, ссылку или текст")
        return

    await state.update_data(audio_file_id=audio_file_id, spotify_link=spotify_link, vibe_track=vibe_track)

    data = await state.get_data()
    user_id = message.from_user.id

    users[user_id] = {
        "name": data.get("name", "Аноним"),
        "username": data.get("username"),
        "age": data.get("age", 18),
        "city": data.get("city", "Не указан"),
        "lat": data.get("lat", 0),
        "lon": data.get("lon", 0),
        "gender": data.get("gender", "other"),
        "interests": data.get("interests", ""),
        "photo": data.get("photo"),
        "voice": data.get("voice"),
        "vibe_track": data.get("vibe_track", "Не указан"),
        "audio_file_id": data.get("audio_file_id"),
        "spotify_link": data.get("spotify_link"),
        "created_at": datetime.now(),
        "is_vip": False,
    }

    daily_likes[user_id] = 0
    likes[user_id] = []
    matches[user_id] = []

    await state.clear()
    save_all_data()

    await message.answer("✅ Анкета создана!", reply_markup=get_main_keyboard())
    await message.answer(format_profile_card(user_id), parse_mode=ParseMode.MARKDOWN)

    if audio_file_id:
        await message.answer_audio(audio_file_id, caption="🎵 Твой вайб-трек")


# ============ ПРОСМОТР АНКЕТ ============
@router.message(F.text == "🔮 Смотреть анкеты")
async def browse_profiles(message: Message):
    user_id = message.from_user.id

    if user_id not in users:
        await message.answer("❌ Сначала создай анкету! /start")
        return

    is_vip = users[user_id].get("is_vip", False)
    daily_count = daily_likes.get(user_id, 0)

    if not is_vip and daily_count >= 3:
        kb = InlineKeyboardMarkup(inline_keyboard=[
            [InlineKeyboardButton(text="💎 VIP за 200 ⭐", callback_data="buy_vip")],
            [InlineKeyboardButton(text="❤️ +10 лайков за 25 ⭐", callback_data="buy_likes")]
        ])
        await message.answer("💎 Лимит лайков на сегодня!\nКупи VIP и лайкай безлимитно:", reply_markup=kb)
        return

    available = []
    for uid, profile in users.items():
        if uid != user_id and uid not in likes.get(user_id, []):
            if users[user_id].get("lat") and profile.get("lat"):
                dist = calculate_distance(
                    users[user_id]["lat"], users[user_id]["lon"],
                    profile["lat"], profile["lon"]
                )
                profile["distance"] = dist
            available.append((uid, profile))

    if not available:
        await message.answer("😢 Пока нет новых анкет\nПригласи друзей!")
        return

    uid, profile = random.choice(available)
    compatibility = calculate_compatibility(user_id, uid)
    distance = profile.get("distance", "???")

    track_info = profile.get("vibe_track", "Не указан")
    if profile.get("audio_file_id"):
        track_info += " 🎵"

    # БЕЗ USERNAME
    card = (
        f"🎭 *{profile['name']}*\n"
        f"🎂 {profile['age']} • 📍 {profile['city']}\n"
        f"📍 Расстояние: {distance} км\n"
        f"🎵 Трек: `{track_info}`\n"
        f"💡 Интересы: _{profile['interests']}_\n"
        f"💜 Совместимость: *{compatibility}%*"
    )

    kb = InlineKeyboardMarkup(inline_keyboard=[
        [
            InlineKeyboardButton(text="❤️ ЛАЙК", callback_data=f"like_{uid}"),
            InlineKeyboardButton(text="👎 МИМО", callback_data=f"skip_{uid}")
        ],
        [
            InlineKeyboardButton(text="🎤 Голос", callback_data=f"voice_{uid}"),
            InlineKeyboardButton(text="🎵 Трек", callback_data=f"track_{uid}")
        ],
        [InlineKeyboardButton(text="💎 Супер-свайп 30⭐", callback_data=f"superswipe_{uid}")]
    ])

    if profile.get("photo"):
        await message.answer_photo(
            profile["photo"],
            caption=card,
            parse_mode=ParseMode.MARKDOWN,
            reply_markup=kb
        )
    else:
        await message.answer(card, parse_mode=ParseMode.MARKDOWN, reply_markup=kb)


# ============ СВАЙПЫ ============
@router.callback_query(F.data.startswith("like_"))
async def process_like(callback: CallbackQuery):
    user_id = callback.from_user.id
    target_id = int(callback.data.replace("like_", ""))

    if user_id not in likes:
        likes[user_id] = []
    likes[user_id].append(target_id)
    daily_likes[user_id] = daily_likes.get(user_id, 0) + 1

    if target_id in likes and user_id in likes[target_id]:
        if user_id not in matches:
            matches[user_id] = []
        if target_id not in matches:
            matches[target_id] = []
        matches[user_id].append(target_id)
        matches[target_id].append(user_id)

        save_all_data()

        my_username = f"@{users[user_id].get('username')}" if users[user_id].get('username') else "нет username"
        target_username = f"@{users[target_id].get('username')}" if users[target_id].get('username') else "нет username"

        match_text = (
            f"💜 *М Э Т Ч !* 💜\n\n"
            f"🎭 Ты: *{users[user_id]['name']}* ({my_username})\n"
            f"🎭 Пара: *{users[target_id]['name']}* ({target_username})\n\n"
            f"💜 Совместимость: *{calculate_compatibility(user_id, target_id)}%*\n\n"
            f"🎉 Начинайте общаться!\n"
            f"💬 Напиши: {target_username}"
        )
        await callback.message.answer(match_text, parse_mode=ParseMode.MARKDOWN)

        my_username_for_target = f"@{users[user_id].get('username')}" if users[user_id].get('username') else \
        users[user_id]['name']
        await bot.send_message(
            target_id,
            f"💜 *У тебя новый мэтч!*\n\n"
            f"🎭 С тобой хочет общаться: *{users[user_id]['name']}*\n"
            f"📱 {my_username_for_target}\n\n"
            f"💬 Напиши ему/ей прямо сейчас!",
            parse_mode=ParseMode.MARKDOWN
        )
    else:
        await callback.answer("❤️ Лайк отправлен!")

    save_all_data()
    await callback.answer()
    await browse_profiles(callback.message)


@router.callback_query(F.data.startswith("skip_"))
async def process_skip(callback: CallbackQuery):
    await callback.answer("👋 Пропущено")
    await browse_profiles(callback.message)


@router.callback_query(F.data.startswith("voice_"))
async def process_voice(callback: CallbackQuery):
    target_id = int(callback.data.replace("voice_", ""))
    profile = users.get(target_id, {})

    if profile.get("voice"):
        await bot.send_voice(callback.from_user.id, profile["voice"])
        await callback.answer("🎤 Голосовое отправлено в личку!")
    else:
        await callback.answer("😢 Нет голосового")


@router.callback_query(F.data.startswith("track_"))
async def process_track(callback: CallbackQuery):
    target_id = int(callback.data.replace("track_", ""))
    profile = users.get(target_id, {})

    if profile.get("audio_file_id"):
        await bot.send_audio(callback.from_user.id, profile["audio_file_id"],
                             caption=f"🎵 Вайб-трек от {profile['name']}")
        await callback.answer("🎵 Трек отправлен в личку!")
    elif profile.get("spotify_link"):
        await bot.send_message(callback.from_user.id,
                               f"🎵 Вайб-трек {profile['name']}:\n{profile['spotify_link']}")
        await callback.answer("🔗 Ссылка отправлена!")
    elif profile.get("vibe_track"):
        await bot.send_message(callback.from_user.id,
                               f"🎵 Вайб-трек {profile['name']}: *{profile['vibe_track']}*")
        await callback.answer("📝 Название отправлено!")
    else:
        await callback.answer("😢 Трек не указан")


@router.callback_query(F.data.startswith("superswipe_"))
async def process_superswipe(callback: CallbackQuery):
    target_id = int(callback.data.replace("superswipe_", ""))

    await bot.send_invoice(
        chat_id=callback.from_user.id,
        title="Супер-свайп",
        description="Твоя анкета сразу покажется этому человеку",
        payload=f"superswipe_{target_id}",
        provider_token="",
        currency="XTR",
        prices=[LabeledPrice(label="Супер-свайп", amount=30)],
    )
    await callback.answer()


# ============ МОЙ ПРОФИЛЬ ============
@router.message(F.text == "👤 Моя анкета")
async def my_profile(message: Message):
    user_id = message.from_user.id

    if user_id not in users:
        await message.answer("❌ Сначала создай анкету! /start")
        return

    users[user_id]["username"] = message.from_user.username
    save_users()

    if users[user_id].get("photo"):
        await message.answer_photo(
            users[user_id]["photo"],
            caption=format_profile_card(user_id),
            parse_mode=ParseMode.MARKDOWN
        )
    else:
        await message.answer(format_profile_card(user_id), parse_mode=ParseMode.MARKDOWN)

    if users[user_id].get("audio_file_id"):
        kb = InlineKeyboardMarkup(inline_keyboard=[
            [InlineKeyboardButton(text="🎵 Послушать трек", callback_data=f"track_{user_id}")]
        ])
        await message.answer("🎵 Твой вайб-трек:", reply_markup=kb)


# ============ РЕДАКТИРОВАНИЕ АНКЕТЫ ============
@router.message(F.text == "✏️ Изменить анкету")
@router.message(Command("edit"))
async def edit_start(message: Message):
    user_id = message.from_user.id

    if user_id not in users:
        await message.answer("❌ Сначала создай анкету! /start")
        return

    p = users[user_id]
    await message.answer(
        f"📋 *Твоя анкета:*\n\n"
        f"👤 Имя: {p['name']}\n"
        f"🎂 Возраст: {p['age']}\n"
        f"📍 Город: {p['city']}\n"
        f"💡 Интересы: {p['interests']}\n"
        f"🎵 Трек: {p.get('vibe_track', 'Не указан')}\n\n"
        f"Что хочешь изменить?",
        parse_mode=ParseMode.MARKDOWN,
        reply_markup=get_edit_keyboard()
    )


@router.callback_query(F.data == "edit_name")
async def edit_name_start(callback: CallbackQuery, state: FSMContext):
    await state.set_state(ProfileEdit.waiting_name)
    await callback.message.answer("👤 Введи новое имя:")
    await callback.answer()


@router.callback_query(F.data == "edit_age")
async def edit_age_start(callback: CallbackQuery, state: FSMContext):
    await state.set_state(ProfileEdit.waiting_age)
    await callback.message.answer("🎂 Введи новый возраст:")
    await callback.answer()


@router.callback_query(F.data == "edit_city")
async def edit_city_start(callback: CallbackQuery, state: FSMContext):
    await state.set_state(ProfileEdit.waiting_city)
    await callback.message.answer("📍 Введи новый город:")
    await callback.answer()


@router.callback_query(F.data == "edit_interests")
async def edit_interests_start(callback: CallbackQuery, state: FSMContext):
    await state.set_state(ProfileEdit.waiting_interests)
    await callback.message.answer("💡 Введи новые интересы (через запятую):")
    await callback.answer()


@router.callback_query(F.data == "edit_photo")
async def edit_photo_start(callback: CallbackQuery, state: FSMContext):
    await state.set_state(ProfileEdit.waiting_photo)
    await callback.message.answer("📸 Отправь новое фото:")
    await callback.answer()


@router.callback_query(F.data == "edit_voice")
async def edit_voice_start(callback: CallbackQuery, state: FSMContext):
    await state.set_state(ProfileEdit.waiting_voice)
    await callback.message.answer("🎤 Отправь новое голосовое:")
    await callback.answer()


@router.callback_query(F.data == "edit_vibe")
async def edit_vibe_start(callback: CallbackQuery, state: FSMContext):
    await state.set_state(ProfileEdit.waiting_vibe_track)
    await callback.message.answer(
        "🎵 Отправь новый вайб-трек:\n"
        "• Аудиофайл\n"
        "• Ссылку Spotify/Apple Music\n"
        "• Или просто название трека"
    )
    await callback.answer()


@router.callback_query(F.data == "edit_cancel")
async def edit_cancel(callback: CallbackQuery, state: FSMContext):
    await state.clear()
    await callback.message.answer("❌ Редактирование отменено", reply_markup=get_main_keyboard())
    await callback.answer()


# ============ СОХРАНЕНИЕ ИЗМЕНЕНИЙ ============
@router.message(ProfileEdit.waiting_name)
async def save_name(message: Message, state: FSMContext):
    user_id = message.from_user.id
    users[user_id]["name"] = message.text
    await state.clear()
    save_users()
    await message.answer(f"✅ Имя изменено на: *{message.text}*", parse_mode=ParseMode.MARKDOWN,
                         reply_markup=get_main_keyboard())


@router.message(ProfileEdit.waiting_age)
async def save_age(message: Message, state: FSMContext):
    if not message.text.isdigit() or int(message.text) < 14 or int(message.text) > 100:
        await message.answer("🚫 Введи реальный возраст (14-100)")
        return
    user_id = message.from_user.id
    users[user_id]["age"] = int(message.text)
    await state.clear()
    save_users()
    await message.answer(f"✅ Возраст изменён на: *{message.text}*", parse_mode=ParseMode.MARKDOWN,
                         reply_markup=get_main_keyboard())


@router.message(ProfileEdit.waiting_city)
async def save_city(message: Message, state: FSMContext):
    user_id = message.from_user.id
    users[user_id]["city"] = message.text
    await state.clear()
    save_users()
    await message.answer(f"✅ Город изменён на: *{message.text}*", parse_mode=ParseMode.MARKDOWN,
                         reply_markup=get_main_keyboard())


@router.message(ProfileEdit.waiting_interests)
async def save_interests(message: Message, state: FSMContext):
    user_id = message.from_user.id
    users[user_id]["interests"] = message.text
    await state.clear()
    save_users()
    await message.answer("✅ Интересы обновлены!", reply_markup=get_main_keyboard())


@router.message(ProfileEdit.waiting_photo, F.photo)
async def save_photo(message: Message, state: FSMContext):
    user_id = message.from_user.id
    users[user_id]["photo"] = message.photo[-1].file_id
    await state.clear()
    save_users()
    await message.answer("✅ Фото обновлено!", reply_markup=get_main_keyboard())


@router.message(ProfileEdit.waiting_photo)
async def save_photo_error(message: Message):
    await message.answer("📸 Отправь именно фото!")


@router.message(ProfileEdit.waiting_voice, F.voice)
async def save_voice(message: Message, state: FSMContext):
    user_id = message.from_user.id
    users[user_id]["voice"] = message.voice.file_id
    await state.clear()
    save_users()
    await message.answer("🎤 Голосовое обновлено!", reply_markup=get_main_keyboard())


@router.message(ProfileEdit.waiting_voice)
async def save_voice_skip(message: Message, state: FSMContext):
    user_id = message.from_user.id
    users[user_id]["voice"] = None
    await state.clear()
    save_users()
    await message.answer("🎤 Голосовое удалено", reply_markup=get_main_keyboard())


@router.message(ProfileEdit.waiting_vibe_track)
async def save_vibe(message: Message, state: FSMContext):
    user_id = message.from_user.id

    if message.audio:
        users[user_id]["audio_file_id"] = message.audio.file_id
        users[user_id]["vibe_track"] = message.audio.title or "Трек"
        if message.audio.performer:
            users[user_id]["vibe_track"] = f"{message.audio.performer} - {message.audio.title}"
        users[user_id]["spotify_link"] = None
    elif message.voice:
        users[user_id]["audio_file_id"] = message.voice.file_id
        users[user_id]["vibe_track"] = "🎤 Голосовой трек"
        users[user_id]["spotify_link"] = None
    elif message.text:
        text = message.text.strip()
        if any(link in text for link in ["spotify.com", "music.apple.com", "youtube.com", "youtu.be"]):
            users[user_id]["spotify_link"] = text
            users[user_id]["audio_file_id"] = None
            users[user_id]["vibe_track"] = "🔗 Музыкальная ссылка"
        else:
            users[user_id]["vibe_track"] = text
            users[user_id]["spotify_link"] = None
            users[user_id]["audio_file_id"] = None
    else:
        await message.answer("🎵 Отправь аудиофайл, ссылку или текст")
        return

    await state.clear()
    save_users()
    await message.answer(f"✅ Вайб-трек обновлён!\n🎵 {users[user_id]['vibe_track']}", reply_markup=get_main_keyboard())


# ============ МЭТЧИ ============
@router.message(F.text == "💌 Мэтчи")
async def my_matches(message: Message):
    user_id = message.from_user.id
    match_ids = matches.get(user_id, [])

    if not match_ids:
        await message.answer("😢 Пока нет мэтчей\nПродолжай свайпать!")
        return

    await message.answer(f"💜 У тебя *{len(match_ids)}* мэтчей!", parse_mode=ParseMode.MARKDOWN)

    for mid in match_ids:
        if mid in users:
            p = users[mid]
            mid_username = f"@{p.get('username')}" if p.get('username') else "нет username"

            kb = InlineKeyboardMarkup(inline_keyboard=[
                [InlineKeyboardButton(text=f"💬 Написать {p['name']}", url=f"tg://user?id={mid}")]
            ])

            await message.answer(
                f"🎭 *{p['name']}*\n"
                f"📱 {mid_username}\n"
                f"🎂 {p['age']} • 📍 {p['city']}\n"
                f"💜 Совместимость: *{calculate_compatibility(user_id, mid)}%*",
                parse_mode=ParseMode.MARKDOWN,
                reply_markup=kb
            )


# ============ МОИ ЛАЙКИ ============
@router.message(F.text == "💜 Мои лайки")
async def my_likes_handler(message: Message):
    user_id = message.from_user.id

    liked_me = []
    for uid, liked_list in likes.items():
        if user_id in liked_list and uid != user_id:
            liked_me.append(uid)

    if not liked_me:
        await message.answer("😢 Тебя пока никто не лайкнул")
        return

    await message.answer(f"💜 Тебя лайкнули *{len(liked_me)}* человек!", parse_mode=ParseMode.MARKDOWN)

    kb = InlineKeyboardMarkup(inline_keyboard=[
        [InlineKeyboardButton(text="🔓 Узнать кто (25 ⭐)", callback_data="reveal_likes")]
    ])
    await message.answer("Хочешь узнать кто именно?", reply_markup=kb)


@router.callback_query(F.data == "reveal_likes")
async def reveal_likes(callback: CallbackQuery):
    await bot.send_invoice(
        chat_id=callback.from_user.id,
        title="Раскрыть лайки",
        description="Узнай, кто тебя лайкнул",
        payload="reveal_likes",
        provider_token="",
        currency="XTR",
        prices=[LabeledPrice(label="Раскрытие", amount=25)],
    )
    await callback.answer()


# ============ ВЕЧЕРИНКА ============
@router.message(F.text == "👥 Вечеринка")
async def party_handler(message: Message):
    await message.answer(
        "🎉 *ВАЙБ-ВЕЧЕРИНКА* 🎉\n\n"
        "Каждую пятницу в 20:00\n"
        "Мини-группы по 4 человека\n"
        "Общая тема для обсуждения\n\n"
        "Хочешь участвовать?",
        parse_mode=ParseMode.MARKDOWN,
        reply_markup=InlineKeyboardMarkup(inline_keyboard=[
            [InlineKeyboardButton(text="🎉 Записаться!", callback_data="party_join")],
            [InlineKeyboardButton(text="ℹ️ Подробнее", callback_data="party_info")]
        ])
    )


@router.callback_query(F.data == "party_join")
async def party_join(callback: CallbackQuery):
    await callback.message.answer("🎉 Ты в списке! Жди пятницу!")
    await callback.answer()


@router.callback_query(F.data == "party_info")
async def party_info(callback: CallbackQuery):
    await callback.message.answer(
        "🎉 *Как это работает:*\n\n"
        "• В пятницу в 20:00 бот соберёт группу из 4 человек\n"
        "• У всех будет общая тема для обсуждения\n"
        "• Чат анонимный на 30 минут\n"
        "• Если понравилось — можно продолжить общение в личке!",
        parse_mode=ParseMode.MARKDOWN
    )
    await callback.answer()


# ============ РАДАР ============
@router.message(F.text == "📍 Радар")
async def radar_handler(message: Message):
    user_id = message.from_user.id

    if user_id not in users or not users[user_id].get("lat"):
        await message.answer("📍 Нужна геолокация! Обнови анкету: /edit")
        return

    my_lat = users[user_id]["lat"]
    my_lon = users[user_id]["lon"]

    nearby = []
    for uid, profile in users.items():
        if uid != user_id and profile.get("lat"):
            dist = calculate_distance(my_lat, my_lon, profile["lat"], profile["lon"])
            if dist <= 50:
                nearby.append((uid, profile, dist))

    nearby.sort(key=lambda x: x[2])

    if not nearby:
        await message.answer("😢 В радиусе 50 км никого нет")
        return

    radar_text = "📍 *РАДАР* (радиус 50 км)\n\n"
    for uid, profile, dist in nearby[:10]:
        emoji = "🟢" if dist < 5 else "🟡" if dist < 20 else "🟠"
        radar_text += f"{emoji} *{profile['name']}* — `{dist} км`\n"

    await message.answer(radar_text, parse_mode=ParseMode.MARKDOWN)


# ============ ВАЙБ-ТРЕК ============
@router.message(F.text == "🎵 Вайб-трек")
async def vibe_track_handler(message: Message):
    user_id = message.from_user.id

    if user_id not in users:
        await message.answer("❌ Сначала создай анкету! /start")
        return

    p = users[user_id]

    if p.get("audio_file_id"):
        await message.answer_audio(p["audio_file_id"], caption=f"🎵 Твой трек: {p.get('vibe_track', '')}")
    elif p.get("spotify_link"):
        await message.answer(f"🎵 Твоя ссылка:\n{p['spotify_link']}")
    elif p.get("vibe_track"):
        await message.answer(f"🎵 Твой трек: *{p['vibe_track']}*", parse_mode=ParseMode.MARKDOWN)
    else:
        await message.answer("🎵 У тебя пока нет трека. Добавь через редактирование анкеты!")


# ============ VIP ============
@router.message(F.text == "💎 VIP-статус")
@router.message(Command("vip"))
async def vip_handler(message: Message):
    await bot.send_invoice(
        chat_id=message.chat.id,
        title="VAIBE VIP на месяц",
        description="Безлимитные лайки + бейдж VIP + приоритет в поиске",
        payload="vip_monthly",
        provider_token="",
        currency="XTR",
        prices=[LabeledPrice(label="VIP статус", amount=200)],
    )


@router.callback_query(F.data == "buy_vip")
async def buy_vip(callback: CallbackQuery):
    await bot.send_invoice(
        chat_id=callback.from_user.id,
        title="VAIBE VIP на месяц",
        description="Безлимитные лайки + бейдж VIP + приоритет в поиске",
        payload="vip_monthly",
        provider_token="",
        currency="XTR",
        prices=[LabeledPrice(label="VIP статус", amount=200)],
    )
    await callback.answer()


@router.callback_query(F.data == "buy_likes")
async def buy_likes(callback: CallbackQuery):
    await bot.send_invoice(
        chat_id=callback.from_user.id,
        title="Пакет лайков",
        description="10 дополнительных лайков",
        payload="extra_likes",
        provider_token="",
        currency="XTR",
        prices=[LabeledPrice(label="10 лайков", amount=25)],
    )
    await callback.answer()


# ============ ОБРАБОТКА ПЛАТЕЖЕЙ ============
@router.pre_checkout_query()
async def pre_checkout(query: PreCheckoutQuery):
    await bot.answer_pre_checkout_query(query.id, ok=True)


@router.message(F.content_type == ContentType.SUCCESSFUL_PAYMENT)
async def success_payment(message: Message):
    user_id = message.from_user.id
    payment = message.successful_payment
    payload = payment.invoice_payload

    if payload == "vip_monthly":
        if user_id in users:
            users[user_id]["is_vip"] = True
            save_users()
        await message.answer("💎 Ты теперь VIP! Безлимитные лайки твои!")

    elif payload == "extra_likes":
        daily_likes[user_id] = max(0, daily_likes.get(user_id, 0) - 10)
        save_all_data()
        await message.answer("❤️ +10 лайков! Продолжай свайпать!")

    elif payload.startswith("superswipe_"):
        target_id = int(payload.replace("superswipe_", ""))
        if target_id in users:
            await bot.send_message(
                target_id,
                f"💎 Кто-то использовал Супер-свайп для тебя!\nОткрывай анкеты: /start"
            )
        await message.answer("💎 Супер-свайп отправлен!")

    elif payload == "reveal_likes":
        liked_me = [uid for uid, lst in likes.items() if user_id in lst]
        if liked_me:
            text = "💜 Тебя лайкнули:\n\n"
            for uid in liked_me:
                if uid in users:
                    u = users[uid]
                    uname = f"@{u.get('username')}" if u.get('username') else ""
                    text += f"• {u['name']} {uname}\n"
            await message.answer(text)
        else:
            await message.answer("Пока никто не лайкнул")


# ============ ЗАПУСК БОТА ============
dp = Dispatcher(storage=MemoryStorage())
dp.include_router(router)


async def main():
    load_all_data()
    logger.info(f"📂 Загружено пользователей: {len(users)}")
    logger.info(f"❤️ Загружено лайков: {len(likes)}")
    logger.info(f"💌 Загружено мэтчей: {len(matches)}")

    await bot.delete_webhook(drop_pending_updates=True)
    logger.info("✅ Бот запущен!")
    await dp.start_polling(bot)


if __name__ == "__main__":
    asyncio.run(main())